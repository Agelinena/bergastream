"""Motor das estatísticas: qualquer período, no fuso da pessoa, com filtros
(playlist, artista, álbum). Base da tela "Estatísticas" e das
retrospectivas (app/stats/recap.py).

Tudo sai de play_history (cada reprodução contada: 30 s ou a metade) e
play_skips. O tempo usa listened_seconds; nas reproduções antigas, sem ele,
usa a duração da faixa e marca a soma como aproximada.
"""
from __future__ import annotations

import re
import uuid
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta

from pydantic import BaseModel

# Provider e id externo preferidos para tocar uma faixa de volta.
_PROVIDER = """(SELECT {col} FROM external_ids x WHERE x.track_id = {tid}
                 ORDER BY CASE provider WHEN 'spotify' THEN 0 WHEN 'deezer' THEN 1 ELSE 2 END
                 LIMIT 1)"""


_TZ = re.compile(r"^[A-Za-z][A-Za-z0-9_+\-]*(/[A-Za-z0-9_+\-]+){0,2}$")


def tz_sql(tz: str) -> str:
    """Fuso como literal SQL. Só nomes no formato IANA (America/Sao_Paulo,
    UTC); quem chama confere antes se o fuso existe."""
    if not _TZ.match(tz):
        raise ValueError(f"fuso inválido: {tz!r}")
    return f"'{tz}'"


@dataclass
class Filters:
    playlist_id: uuid.UUID | None = None
    # Artista principal (sem convidados), comparado sem caixa.
    artist: str | None = None
    album: str | None = None

    def any(self) -> bool:
        return bool(self.playlist_id or self.artist or self.album)


@dataclass
class Scope:
    """De quem: uma pessoa ou o servidor todo (retrospectiva da casa)."""
    user_id: uuid.UUID | None


@dataclass
class _Q:
    """Monta a consulta com parâmetros numerados ($1, $2...)."""
    args: list = field(default_factory=list)

    def p(self, value) -> str:
        self.args.append(value)
        return f"${len(self.args)}"


def base_where(q: _Q, scope: Scope, start: datetime, end: datetime, filters: Filters,
               table: str = "h", at: str = "played_at") -> str:
    parts = [f"{table}.{at} >= {q.p(start)}", f"{table}.{at} < {q.p(end)}"]
    if scope.user_id is not None:
        parts.append(f"{table}.user_id = {q.p(scope.user_id)}")
    if filters.playlist_id:
        parts.append(f"{table}.playlist_id = {q.p(filters.playlist_id)}")
    if filters.artist:
        parts.append(f"artist_key(t.artist) = lower({q.p(filters.artist.strip())})")
    if filters.album:
        parts.append(f"lower(coalesce(t.album, '')) = lower({q.p(filters.album.strip())})")
    return " AND ".join(parts)


# ── Modelos ─────────────────────────────────────────────────────

class Totals(BaseModel):
    plays: int = 0
    seconds: int = 0
    # Parte do tempo veio da duração da faixa (antes de gravar o tempo real).
    estimated: bool = False
    tracks: int = 0
    artists: int = 0
    albums: int = 0
    days: int = 0
    skips: int = 0


class TopTrack(BaseModel):
    provider: str
    external_id: str
    title: str
    artist: str
    album: str = ""
    duration_seconds: int = 0
    isrc: str | None = None
    cover_url: str | None = None
    release_year: int | None = None
    plays: int = 0
    seconds: int = 0


class TopArtist(BaseModel):
    name: str
    image_url: str | None = None
    plays: int = 0
    seconds: int = 0


class TopAlbum(BaseModel):
    title: str
    artist: str
    cover_url: str | None = None
    plays: int = 0
    seconds: int = 0


class TopPlaylist(BaseModel):
    id: str
    name: str
    cover_url: str | None = None
    plays: int = 0
    seconds: int = 0


class TopGenre(BaseModel):
    name: str
    plays: int = 0
    share: float = 0.0


class Bucket(BaseModel):
    key: str
    plays: int = 0
    seconds: int = 0


class FirstPlay(BaseModel):
    track: TopTrack
    played_at: datetime


class Decades(BaseModel):
    buckets: list[Bucket] = []
    # Ano "do meio" do que se ouviu (pelas reproduções).
    median_year: int | None = None
    # Quanto das reproduções tem ano conhecido (o preenchimento é aos poucos).
    coverage: float = 0.0


class Summary(BaseModel):
    start: datetime
    end: datetime
    totals: Totals
    previous: Totals | None = None
    top_tracks: list[TopTrack] = []
    top_artists: list[TopArtist] = []
    top_albums: list[TopAlbum] = []
    top_playlists: list[TopPlaylist] = []
    top_genres: list[TopGenre] = []
    by_month: list[Bucket] = []
    by_weekday: list[Bucket] = []   # "1" = segunda ... "7" = domingo
    by_hour: list[Bucket] = []      # "0" ... "23"
    biggest_day: Bucket | None = None
    first: FirstPlay | None = None
    discoveries: list[TopArtist] = []
    discoveries_count: int = 0
    decades: Decades = Decades()
    streak_days: int = 0


# ── Consultas ───────────────────────────────────────────────────

def _secs(alias: str = "h") -> str:
    return f"coalesce({alias}.listened_seconds, t.duration_seconds, 0)"


async def totals(conn, scope: Scope, start: datetime, end: datetime, tz: str,
                 filters: Filters) -> Totals:
    q = _Q()
    where = base_where(q, scope, start, end, filters)
    row = await conn.fetchrow(
        f"""SELECT count(*) AS plays, coalesce(sum({_secs()}), 0) AS seconds,
                   coalesce(bool_or(h.listened_seconds IS NULL), false) AS estimated,
                   count(DISTINCT h.track_id) AS tracks,
                   count(DISTINCT artist_key(t.artist)) AS artists,
                   count(DISTINCT lower(coalesce(t.album, '')) || '|' || artist_key(t.artist))
                       FILTER (WHERE coalesce(t.album, '') <> '') AS albums,
                   count(DISTINCT (h.played_at AT TIME ZONE {tz_sql(tz)})::date) AS days
            FROM play_history h JOIN tracks t ON t.id = h.track_id WHERE {where}""",
        *q.args)
    q2 = _Q()
    skip_where = base_where(q2, scope, start, end, filters, table="s", at="skipped_at")
    skips = await conn.fetchval(
        f"""SELECT count(*) FROM play_skips s JOIN tracks t ON t.id = s.track_id
            WHERE {skip_where}""", *q2.args)
    return Totals(**dict(row), skips=skips)


async def summary(conn, scope: Scope, start: datetime, end: datetime, tz: str,
                  filters: Filters, limit: int = 50, compare: bool = True) -> Summary:
    out = Summary(start=start, end=end,
                  totals=await totals(conn, scope, start, end, tz, filters))
    if compare:
        span = end - start
        out.previous = await totals(conn, scope, start - span, start, tz, filters)
    if out.totals.plays == 0:
        return out

    q = _Q()
    where = base_where(q, scope, start, end, filters)
    lim = int(limit)
    tz_p = tz_sql(tz)
    base = f"FROM play_history h JOIN tracks t ON t.id = h.track_id WHERE {where}"
    secs = _secs()

    tracks = await conn.fetch(
        f"""SELECT t.id, t.title, t.artist, coalesce(t.album, '') AS album,
                   coalesce(t.duration_seconds, 0) AS duration_seconds, t.isrc, t.cover_url,
                   t.release_year, count(*) AS plays, sum({secs}) AS seconds,
                   {_PROVIDER.format(col='provider', tid='t.id')} AS provider,
                   {_PROVIDER.format(col='external_id', tid='t.id')} AS external_id
            {base} GROUP BY t.id ORDER BY plays DESC, seconds DESC, t.title LIMIT {lim}""",
        *q.args)
    out.top_tracks = [_track(r) for r in tracks]

    artists = await conn.fetch(
        f"""SELECT min(main_artist(t.artist)) AS name, count(*) AS plays, sum({secs}) AS seconds,
                   coalesce(max(a.image_url), max(t.cover_url)) AS image_url
            {base.replace('WHERE', 'LEFT JOIN artist_tags a ON a.artist_key = artist_key(t.artist) WHERE', 1)}
            GROUP BY artist_key(t.artist) ORDER BY plays DESC, seconds DESC, name LIMIT {lim}""",
        *q.args)
    out.top_artists = [TopArtist(**dict(r)) for r in artists]

    albums = await conn.fetch(
        f"""SELECT min(t.album) AS title, min(main_artist(t.artist)) AS artist,
                   max(t.cover_url) AS cover_url, count(*) AS plays, sum({secs}) AS seconds
            {base} AND coalesce(t.album, '') <> ''
            GROUP BY lower(t.album), artist_key(t.artist)
            ORDER BY plays DESC, seconds DESC, title LIMIT {lim}""", *q.args)
    out.top_albums = [TopAlbum(**dict(r)) for r in albums]

    playlists = await conn.fetch(
        f"""SELECT p.id, p.name, p.cover_path, p.updated_at, count(*) AS plays,
                   sum({secs}) AS seconds
            {base.replace('WHERE', 'JOIN playlists p ON p.id = h.playlist_id WHERE', 1)}
            GROUP BY p.id ORDER BY plays DESC, p.name LIMIT {lim}""", *q.args)
    out.top_playlists = [
        TopPlaylist(id=str(r["id"]), name=r["name"], plays=r["plays"], seconds=r["seconds"],
                    cover_url=(f"/api/playlists/{r['id']}/cover?v={int(r['updated_at'].timestamp())}"
                               if r["cover_path"] else None))
        for r in playlists]

    genres = await conn.fetch(
        f"""SELECT g AS name, count(*) AS plays
            {base.replace('WHERE', 'JOIN artist_tags a ON a.artist_key = artist_key(t.artist) CROSS JOIN LATERAL unnest(a.tags[1:3]) AS g WHERE', 1)}
            GROUP BY g ORDER BY plays DESC, g LIMIT 10""", *q.args)
    tagged = await conn.fetchval(
        f"""SELECT count(*) {base.replace('WHERE', 'JOIN artist_tags a ON a.artist_key = artist_key(t.artist) WHERE', 1)}
              AND cardinality(a.tags) > 0""", *q.args)
    out.top_genres = [TopGenre(name=r["name"], plays=r["plays"],
                               share=round(r["plays"] / tagged, 4) if tagged else 0.0)
                      for r in genres]

    def buckets(rows) -> list[Bucket]:
        return [Bucket(key=str(r["k"]), plays=r["plays"], seconds=r["seconds"]) for r in rows]

    local = f"(h.played_at AT TIME ZONE {tz_p})"
    out.by_month = buckets(await conn.fetch(
        f"""SELECT to_char({local}, 'YYYY-MM') AS k, count(*) AS plays, sum({secs}) AS seconds
            {base} GROUP BY 1 ORDER BY 1""", *q.args))
    out.by_weekday = buckets(await conn.fetch(
        f"""SELECT extract(isodow FROM {local})::int AS k, count(*) AS plays, sum({secs}) AS seconds
            {base} GROUP BY 1 ORDER BY 1""", *q.args))
    out.by_hour = buckets(await conn.fetch(
        f"""SELECT extract(hour FROM {local})::int AS k, count(*) AS plays, sum({secs}) AS seconds
            {base} GROUP BY 1 ORDER BY 1""", *q.args))

    days = await conn.fetch(
        f"""SELECT {local}::date AS d, count(*) AS plays, sum({secs}) AS seconds
            {base} GROUP BY 1 ORDER BY 1""", *q.args)
    if days:
        big = max(days, key=lambda r: (r["seconds"], r["plays"]))
        out.biggest_day = Bucket(key=big["d"].isoformat(), plays=big["plays"], seconds=big["seconds"])
        out.streak_days = longest_streak([r["d"] for r in days])

    first = await conn.fetchrow(
        f"""SELECT t.id, t.title, t.artist, coalesce(t.album, '') AS album,
                   coalesce(t.duration_seconds, 0) AS duration_seconds, t.isrc, t.cover_url,
                   t.release_year, 1 AS plays, 0 AS seconds, h.played_at,
                   {_PROVIDER.format(col='provider', tid='t.id')} AS provider,
                   {_PROVIDER.format(col='external_id', tid='t.id')} AS external_id
            {base} ORDER BY h.played_at LIMIT 1""", *q.args)
    if first:
        out.first = FirstPlay(track=_track(first), played_at=first["played_at"])

    if scope.user_id is not None and not filters.any():
        # Artistas ouvidos pela primeira vez (em toda a história da pessoa)
        # dentro do período.
        rows = await conn.fetch(
            f"""WITH firsts AS (
                    SELECT artist_key(t.artist) AS k, min(h.played_at) AS first_at
                    FROM play_history h JOIN tracks t ON t.id = h.track_id
                    WHERE h.user_id = $3 GROUP BY 1)
                SELECT min(main_artist(t.artist)) AS name, count(*) AS plays,
                       sum({secs}) AS seconds,
                       coalesce(max(a.image_url), max(t.cover_url)) AS image_url
                FROM play_history h JOIN tracks t ON t.id = h.track_id
                JOIN firsts f ON f.k = artist_key(t.artist) AND f.first_at >= $1
                LEFT JOIN artist_tags a ON a.artist_key = artist_key(t.artist)
                WHERE {where}
                GROUP BY artist_key(t.artist) ORDER BY plays DESC, name""", *q.args)
        out.discoveries_count = len(rows)
        out.discoveries = [TopArtist(**dict(r)) for r in rows[:10]]

    decades = await conn.fetch(
        f"""SELECT (t.release_year / 10 * 10) AS k, t.release_year AS y, count(*) AS plays,
                   sum({secs}) AS seconds
            {base} AND t.release_year IS NOT NULL GROUP BY 1, 2 ORDER BY 2""", *q.args)
    known = sum(r["plays"] for r in decades)
    by_decade: dict[int, list[int]] = {}
    for r in decades:
        acc = by_decade.setdefault(r["k"], [0, 0])
        acc[0] += r["plays"]
        acc[1] += r["seconds"]
    median = None
    if known:
        half, seen = known / 2, 0
        for r in decades:
            seen += r["plays"]
            if seen >= half:
                median = r["y"]
                break
    out.decades = Decades(
        buckets=[Bucket(key=f"{k}s", plays=v[0], seconds=v[1]) for k, v in sorted(by_decade.items())],
        median_year=median, coverage=round(known / out.totals.plays, 4))
    return out


def _track(r) -> TopTrack:
    return TopTrack(
        provider=r["provider"] or "bergastream", external_id=r["external_id"] or str(r["id"]),
        title=r["title"], artist=r["artist"], album=r["album"],
        duration_seconds=r["duration_seconds"], isrc=r["isrc"], cover_url=r["cover_url"],
        release_year=r["release_year"], plays=r["plays"], seconds=r["seconds"] or 0)


def longest_streak(days: list[date]) -> int:
    """Maior sequência de dias seguidos (lista ordenada, sem repetidos)."""
    best = cur = 0
    prev: date | None = None
    for d in days:
        cur = cur + 1 if prev is not None and d - prev == timedelta(days=1) else 1
        best = max(best, cur)
        prev = d
    return best
