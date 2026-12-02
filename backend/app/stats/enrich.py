"""Completa as faixas ouvidas com o que as estatísticas precisam e o
catálogo não traz: ano do primeiro lançamento (MusicBrainz), gêneros do artista
principal (tags do Last.fm, que o rádio já usa) e a foto dele (Deezer).

Roda no worker, aos poucos e com pausa entre pedidos: primeiro as faixas
ouvidas mais recentemente. Sem LASTFM_API_KEY, os gêneros ficam de fora
(a foto continua).
"""
from __future__ import annotations

import asyncio
import logging
import time

import httpx

from app.config import settings
from app.radio.sources import lastfm_tags
from app.search import deezer

logger = logging.getLogger("bergastream.stats.enrich")

BATCH = 20
PAUSE = 1.0          # entre pedidos a uma fonte
IDLE = 300           # sem nada a fazer, olha de novo em 5 min
TAGS_MAX_AGE_DAYS = 180

# Tags do Last.fm que não são gênero.
NOT_GENRE = {
    "seen live", "favorites", "favourite", "favorite", "love", "awesome", "beautiful",
    "male vocalists", "female vocalists", "male vocalist", "female vocalist",
    "under 2000 listeners", "spotify", "albums i own", "all", "my favorite",
}


def clean_tags(tags: list[str]) -> list[str]:
    out = []
    for t in tags:
        t = t.strip().lower()
        if not t or t in NOT_GENRE or t.isdigit() or len(t) > 30:
            continue
        if t.endswith("s") and t[:-1].isdigit():  # "80s" vira década, não gênero
            continue
        out.append(t)
    return out[:8]


MUSICBRAINZ = "https://musicbrainz.org/ws/2"
_UA = {"User-Agent": "Bergastream/1.0 (self-hosted music server)"}
# O MusicBrainz pede no máximo 1 pedido por segundo.
MB_PAUSE = 1.1


def _year(date: str | None) -> int | None:
    y = (date or "")[:4]
    return int(y) if y.isdigit() and 1900 <= int(y) <= 2100 else None


def _mb(path: str, **params) -> dict:
    with httpx.Client(timeout=15, headers=_UA) as cli:
        r = cli.get(f"{MUSICBRAINZ}{path}", params={"fmt": "json", **params})
    time.sleep(MB_PAUSE)
    return r.json() if r.status_code == 200 else {}


def release_year(title: str, artist: str, isrc: str | None) -> int | None:
    """Ano do primeiro lançamento da gravação.

    MusicBrainz primeiro (first-release-date: o original, e não a
    remasterização ou a coletânea): pelo ISRC, senão pela busca. O Deezer
    só de reserva, porque dá o ano do lançamento em que a faixa está.
    """
    years: list[int] = []
    if isrc:
        for rec in _mb(f"/isrc/{isrc}").get("recordings") or []:
            if (y := _year(rec.get("first-release-date"))):
                years.append(y)
    if not years:
        q = f'recording:"{title}" AND artist:"{artist}"'.replace("\\", "")
        for rec in _mb("/recording", query=q, limit=5).get("recordings") or []:
            if int(rec.get("score") or 0) >= 90 and (y := _year(rec.get("first-release-date"))):
                years.append(y)
    if years:
        return min(years)
    track = None
    if isrc:
        try:
            track = deezer.get(f"/track/isrc:{isrc}")
        except Exception:
            track = None
    if not track:
        found = deezer.get("/search", q=f'artist:"{artist}" track:"{title}"', limit=3).get("data") or []
        if found:
            try:
                track = deezer.get(f"/track/{found[0]['id']}")
            except Exception:
                track = None
    if not track:
        return None
    return _year(track.get("release_date") or (track.get("album") or {}).get("release_date"))


async def enrich_years(pool) -> int:
    rows = await pool.fetch(
        """SELECT t.id, t.title, t.artist, t.isrc
           FROM tracks t
           JOIN LATERAL (SELECT max(played_at) AS last FROM play_history h
                         WHERE h.track_id = t.id) h ON h.last IS NOT NULL
           WHERE t.enriched_at IS NULL
           ORDER BY h.last DESC LIMIT $1""", BATCH)
    for r in rows:
        try:
            year = await asyncio.to_thread(release_year, r["title"], r["artist"], r["isrc"])
        except Exception as exc:
            logger.info("[stats] ano de %s: %s", r["title"], exc)
            year = None
        await pool.execute(
            "UPDATE tracks SET release_year = coalesce($2, release_year), enriched_at = now() WHERE id = $1",
            r["id"], year)
        await asyncio.sleep(PAUSE)
    return len(rows)


def artist_image(name: str) -> str | None:
    """Foto do artista pelo Deezer (o primeiro com o mesmo nome)."""
    found = deezer.get("/search/artist", q=name, limit=5).get("data") or []
    want = name.strip().lower()
    for a in found:
        if (a.get("name") or "").strip().lower() == want:
            return a.get("picture_xl") or a.get("picture_big")
    return None


async def enrich_tags(pool) -> int:
    rows = await pool.fetch(
        f"""SELECT artist_key(t.artist) AS key, min(main_artist(t.artist)) AS artist,
                   max(h.played_at) AS last
            FROM play_history h JOIN tracks t ON t.id = h.track_id
            LEFT JOIN artist_tags a ON a.artist_key = artist_key(t.artist)
            WHERE a.artist_key IS NULL OR a.fetched_at < now() - interval '{TAGS_MAX_AGE_DAYS} days'
            GROUP BY 1 ORDER BY last DESC LIMIT $1""", BATCH)
    for r in rows:
        if not r["key"]:
            continue
        tags: list[str] = []
        if settings.lastfm_api_key:
            try:
                tags = clean_tags(await asyncio.to_thread(lastfm_tags, r["artist"]))
            except Exception as exc:
                logger.info("[stats] gêneros de %s: %s", r["artist"], exc)
        try:
            image = await asyncio.to_thread(artist_image, r["artist"])
        except Exception as exc:
            logger.info("[stats] foto de %s: %s", r["artist"], exc)
            image = None
        await pool.execute(
            """INSERT INTO artist_tags (artist_key, artist, tags, image_url, fetched_at)
               VALUES ($1, $2, $3, $4, now())
               ON CONFLICT (artist_key) DO UPDATE
                  SET tags = excluded.tags, artist = excluded.artist, fetched_at = now(),
                      image_url = coalesce(excluded.image_url, artist_tags.image_url)""",
            r["key"], r["artist"], tags, image)
        await asyncio.sleep(PAUSE)
    return len(rows)


async def run_forever(pool) -> None:
    """Loop do worker: completa em lotes e descansa quando não há o que fazer."""
    while True:
        try:
            done = await enrich_years(pool) + await enrich_tags(pool)
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            logger.warning("[stats] enriquecimento: %s", exc)
            done = 0
        await asyncio.sleep(5 if done else IDLE)
