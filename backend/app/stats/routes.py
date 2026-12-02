"""Estatísticas e retrospectivas: /api/me/statistics, /api/me/recaps,
/api/me/recap/{ano}[/{mês}], /api/server/recap/{ano}[/{mês}].

O app manda o fuso (tz, IANA) para os dias, horas e meses saírem no
horário da pessoa. Sem ele, America/Sao_Paulo.
"""
from __future__ import annotations

import uuid
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel

from app.auth.dependencies import CurrentUser, current_user
from app.core.db import get_pool
from app.playlists import notify
from app.playlists import repository as playlists_repo
from app.playlists import service as playlists_service
from app.stats import recap as recaps
from app.stats import service as stats
from app.stats.service import Filters, Scope

router = APIRouter(prefix="/api", tags=["stats"])

DEFAULT_TZ = "America/Sao_Paulo"
TOP_PLAYLIST = 100


def zone(tz: str | None) -> str:
    tz = tz or DEFAULT_TZ
    try:
        ZoneInfo(tz)
        stats.tz_sql(tz)
    except (ZoneInfoNotFoundError, ValueError) as exc:
        raise HTTPException(422, "Fuso horário inválido.") from exc
    return tz


def month_or_none(month: int | None) -> int | None:
    if month is not None and not 1 <= month <= 12:
        raise HTTPException(422, "Mês inválido.")
    return month


@router.get("/me/statistics", response_model=stats.Summary)
async def statistics(
    start: date = Query(alias="from"),
    end: date = Query(alias="to", description="Último dia, incluído"),
    tz: str | None = None,
    playlist_id: uuid.UUID | None = None,
    artist: str | None = Query(None, max_length=200),
    album: str | None = Query(None, max_length=200),
    limit: int = Query(50, ge=1, le=200),
    user: CurrentUser = Depends(current_user),
):
    """Estatísticas de qualquer período (dias inteiros, no fuso), com filtros."""
    tz = zone(tz)
    if end < start or (end - start).days > 366 * 30:
        raise HTTPException(422, "Período inválido.")
    z = ZoneInfo(tz)
    begin = datetime(start.year, start.month, start.day, tzinfo=z)
    finish = datetime(end.year, end.month, end.day, tzinfo=z) + timedelta(days=1)
    pool = get_pool()
    async with pool.acquire() as conn:
        return await stats.summary(
            conn, Scope(uuid.UUID(str(user.id))), begin, finish, tz,
            Filters(playlist_id=playlist_id, artist=artist, album=album), limit=limit)


@router.get("/me/recaps", response_model=list[recaps.RecapInfo])
async def my_recaps(tz: str | None = None, user: CurrentUser = Depends(current_user)):
    """Retrospectivas disponíveis: anos (desde dezembro) e meses fechados."""
    pool = get_pool()
    async with pool.acquire() as conn:
        return await recaps.list_recaps(conn, uuid.UUID(str(user.id)), zone(tz))


async def _recap(user: CurrentUser, year: int, month: int | None, tz: str | None) -> recaps.Recap:
    tz = zone(tz)
    month_or_none(month)
    ok, _ = recaps.available(datetime.now(ZoneInfo(tz)), year, month)
    if not ok:
        raise HTTPException(404, "Essa retrospectiva ainda não saiu.")
    pool = get_pool()
    async with pool.acquire() as conn:
        return await recaps.build(conn, uuid.UUID(str(user.id)), year, month, tz)


@router.get("/me/recap/{year}", response_model=recaps.Recap)
async def recap_year(year: int, tz: str | None = None, user: CurrentUser = Depends(current_user)):
    return await _recap(user, year, None, tz)


@router.get("/me/recap/{year}/{month}", response_model=recaps.Recap)
async def recap_month(year: int, month: int, tz: str | None = None,
                      user: CurrentUser = Depends(current_user)):
    return await _recap(user, year, month, tz)


async def _household(year: int, month: int | None, tz: str | None) -> recaps.Recap:
    tz = zone(tz)
    month_or_none(month)
    ok, _ = recaps.available(datetime.now(ZoneInfo(tz)), year, month)
    if not ok:
        raise HTTPException(404, "Essa retrospectiva ainda não saiu.")
    pool = get_pool()
    async with pool.acquire() as conn:
        return await recaps.household(conn, year, month, tz)


@router.get("/server/recap/{year}", response_model=recaps.Recap)
async def household_year(year: int, tz: str | None = None, _: CurrentUser = Depends(current_user)):
    return await _household(year, None, tz)


@router.get("/server/recap/{year}/{month}", response_model=recaps.Recap)
async def household_month(year: int, month: int, tz: str | None = None,
                          _: CurrentUser = Depends(current_user)):
    return await _household(year, month, tz)


class TopPlaylistOut(BaseModel):
    id: str
    name: str
    tracks: int


@router.post("/me/recap/{year}/playlist", response_model=TopPlaylistOut)
async def top_playlist(year: int, month: int | None = None, tz: str | None = None,
                       user: CurrentUser = Depends(current_user)):
    """Cria a playlist "Top 100 de 2026" (ou do mês) com as mais ouvidas."""
    tz = zone(tz)
    month_or_none(month)
    start, end = recaps.period(year, month, tz)
    uid = uuid.UUID(str(user.id))
    pool = get_pool()
    rows = await pool.fetch(
        """SELECT h.track_id FROM play_history h WHERE h.user_id = $1
             AND h.played_at >= $2 AND h.played_at < $3
           GROUP BY h.track_id ORDER BY count(*) DESC, max(h.played_at) DESC LIMIT $4""",
        uid, start, end, TOP_PLAYLIST)
    if not rows:
        raise HTTPException(404, "Nada ouvido nesse período.")
    label = f"{recaps.MONTHS[month - 1]} de {year}" if month else str(year)
    name = f"Top {len(rows)} de {label}"
    playlist_id = await pool.fetchval(
        "INSERT INTO playlists (user_id, name, description) VALUES ($1, $2, $3) RETURNING id",
        uid, name, "As mais ouvidas, da retrospectiva do Bergastream.")
    for r in rows:
        await playlists_repo.add_track_to_playlist(pool, str(playlist_id), str(r["track_id"]), str(uid))
    await notify.changed(pool, user.id, [str(playlist_id)])
    summary = await playlists_service.summary(pool, str(playlist_id), user.id)
    return TopPlaylistOut(id=str(playlist_id), name=summary.name, tracks=len(rows))
