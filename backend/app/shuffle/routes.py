"""Modo seed do aleatório: /api/shuffle-seeds.

O app sorteia a seed e calcula a ordem sozinho (hash de seed + música). O
servidor só guarda o histórico de cada usuário: de onde veio a seed, quando
foi usada, se é favorita, e quais músicas tocaram nela (play_history). Uma
seed some 30 dias depois do último uso, salvo as favoritas.
"""
from __future__ import annotations

import re
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field

from app.auth.dependencies import CurrentUser, current_user
from app.core.db import get_pool

router = APIRouter(prefix="/api/shuffle-seeds", tags=["shuffle"])

RETENTION_DAYS = 30
SEED_RE = re.compile(r"^[0-9a-f]{16}$")


class SeedOrigin(BaseModel):
    """De onde a seed embaralhou: uma playlist ou um álbum."""
    origin_kind: str = Field(pattern=r"^(playlist|album)$")
    # Playlist: o id. Álbum: "<provider>:<id do álbum>".
    origin_id: str = Field(min_length=1, max_length=200)
    origin_name: str = Field(default="", max_length=200)


class SeedIn(SeedOrigin):
    started_at: datetime | None = None


class SeedOut(SeedOrigin):
    seed: str
    started_at: datetime
    last_used_at: datetime
    favorite: bool
    plays: int = 0


class SeedPatch(BaseModel):
    favorite: bool


class SeedPlay(BaseModel):
    provider: str
    external_id: str
    title: str
    artist: str
    album: str = ""
    duration_seconds: int = 0
    isrc: str | None = None
    cover_url: str | None = None
    played_at: datetime


def check_seed(seed: str) -> str:
    if not SEED_RE.match(seed):
        raise HTTPException(422, "Seed inválida (16 caracteres hexadecimais).")
    return seed


async def expire(conn) -> None:
    """Apaga as seeds paradas há mais de 30 dias (não favoritas) e solta as
    reproduções que apontavam para elas."""
    await conn.execute(
        f"""DELETE FROM shuffle_seeds
            WHERE NOT favorite AND last_used_at < now() - interval '{RETENTION_DAYS} days'""")
    await conn.execute(
        """UPDATE play_history h SET shuffle_seed = NULL
           WHERE h.shuffle_seed IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM shuffle_seeds s
                             WHERE s.user_id = h.user_id AND s.seed = h.shuffle_seed)""")


async def upsert(conn, user_id, seed: str, origin: SeedOrigin, used_at: datetime | None) -> None:
    """Cria a seed ou marca o uso (a origem não muda; o nome acompanha a
    playlist renomeada)."""
    await conn.execute(
        """INSERT INTO shuffle_seeds (user_id, seed, origin_kind, origin_id, origin_name,
                                      started_at, last_used_at)
           VALUES ($1, $2, $3, $4, $5, coalesce($6, now()), coalesce($6, now()))
           ON CONFLICT (user_id, seed) DO UPDATE
              SET last_used_at = greatest(shuffle_seeds.last_used_at, excluded.last_used_at),
                  origin_name = CASE WHEN excluded.origin_name = '' THEN shuffle_seeds.origin_name
                                     ELSE excluded.origin_name END""",
        user_id, seed, origin.origin_kind, origin.origin_id, origin.origin_name, used_at)


_SELECT = """SELECT s.seed, s.origin_kind, s.origin_id, s.origin_name, s.started_at,
                    s.last_used_at, s.favorite,
                    (SELECT count(*) FROM play_history h
                     WHERE h.user_id = s.user_id AND h.shuffle_seed = s.seed) AS plays
             FROM shuffle_seeds s"""


@router.get("", response_model=list[SeedOut])
async def list_seeds(
    limit: int = Query(100, ge=1, le=500),
    user: CurrentUser = Depends(current_user),
):
    """As seeds do usuário: favoritas primeiro, depois as mais recentes."""
    pool = get_pool()
    async with pool.acquire() as conn:
        await expire(conn)
        rows = await conn.fetch(
            f"""{_SELECT} WHERE s.user_id = $1
                ORDER BY s.favorite DESC, s.last_used_at DESC LIMIT $2""",
            user.id, limit)
    return [SeedOut(**dict(r)) for r in rows]


@router.put("/{seed}", response_model=SeedOut)
async def put_seed(seed: str, body: SeedIn, user: CurrentUser = Depends(current_user)):
    """Aleatório começou (ou "tocar de novo"): registra a seed ou o uso."""
    check_seed(seed)
    pool = get_pool()
    async with pool.acquire() as conn:
        await expire(conn)
        await upsert(conn, user.id, seed, body, body.started_at)
        row = await conn.fetchrow(f"{_SELECT} WHERE s.user_id = $1 AND s.seed = $2", user.id, seed)
    return SeedOut(**dict(row))


@router.patch("/{seed}", response_model=SeedOut)
async def patch_seed(seed: str, body: SeedPatch, user: CurrentUser = Depends(current_user)):
    """Favoritar (fica sem prazo) ou desfavoritar (volta a contar 30 dias
    a partir do último uso)."""
    check_seed(seed)
    pool = get_pool()
    async with pool.acquire() as conn:
        status = await conn.execute(
            "UPDATE shuffle_seeds SET favorite = $3 WHERE user_id = $1 AND seed = $2",
            user.id, seed, body.favorite)
        if status.endswith(" 0"):
            raise HTTPException(404, "Seed não encontrada.")
        row = await conn.fetchrow(f"{_SELECT} WHERE s.user_id = $1 AND s.seed = $2", user.id, seed)
    return SeedOut(**dict(row))


@router.delete("/{seed}", status_code=204)
async def delete_seed(seed: str, user: CurrentUser = Depends(current_user)):
    check_seed(seed)
    pool = get_pool()
    async with pool.acquire() as conn, conn.transaction():
        await conn.execute(
            "DELETE FROM shuffle_seeds WHERE user_id = $1 AND seed = $2", user.id, seed)
        await conn.execute(
            "UPDATE play_history SET shuffle_seed = NULL WHERE user_id = $1 AND shuffle_seed = $2",
            user.id, seed)


@router.get("/{seed}/plays", response_model=list[SeedPlay])
async def seed_plays(seed: str, user: CurrentUser = Depends(current_user)):
    """O que tocou nesta seed, na ordem."""
    check_seed(seed)
    pool = get_pool()
    rows = await pool.fetch(
        """SELECT t.id, t.title, t.artist, coalesce(t.album, '') AS album,
                  coalesce(t.duration_seconds, 0) AS duration_seconds, t.isrc, t.cover_url,
                  h.played_at,
                  (SELECT provider FROM external_ids x WHERE x.track_id = t.id
                   ORDER BY CASE provider WHEN 'spotify' THEN 0 WHEN 'deezer' THEN 1 ELSE 2 END
                   LIMIT 1) AS provider,
                  (SELECT external_id FROM external_ids x WHERE x.track_id = t.id
                   ORDER BY CASE provider WHEN 'spotify' THEN 0 WHEN 'deezer' THEN 1 ELSE 2 END
                   LIMIT 1) AS external_id
           FROM play_history h JOIN tracks t ON t.id = h.track_id
           WHERE h.user_id = $1 AND h.shuffle_seed = $2
             AND EXISTS (SELECT 1 FROM shuffle_seeds s WHERE s.user_id = $1 AND s.seed = $2)
           ORDER BY h.played_at""",
        user.id, seed)
    return [
        SeedPlay(provider=r["provider"] or "bergastream",
                 external_id=r["external_id"] or str(r["id"]),
                 title=r["title"], artist=r["artist"], album=r["album"],
                 duration_seconds=r["duration_seconds"], isrc=r["isrc"],
                 cover_url=r["cover_url"], played_at=r["played_at"])
        for r in rows
    ]
