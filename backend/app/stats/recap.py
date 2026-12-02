"""Retrospectivas mensais e anuais (estilo Wrapped) e o que vai além do
resumo do período: corrida dos artistas mês a mês, tipo de ouvinte,
máquina do tempo (anos anteriores), ranking de fãs no servidor e o gêmeo
musical.

Disponibilidade: a mensal sai no 1º dia do mês seguinte; a anual sai em
1º de dezembro (parcial, atualiza até 31/12) e fica final em janeiro.
"""
from __future__ import annotations

import math
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo

from pydantic import BaseModel

from app.stats import service as stats
from app.stats.service import Filters, Scope, Summary, TopArtist, TopTrack, tz_sql

MONTHS = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto",
          "setembro", "outubro", "novembro", "dezembro"]


class RecapInfo(BaseModel):
    kind: str            # "month" | "year"
    year: int
    month: int | None = None
    title: str
    # A anual de dezembro ainda vai mudar até 31/12.
    final: bool = True


class RaceEntry(BaseModel):
    name: str
    plays: int


class RaceStep(BaseModel):
    month: str           # "2026-03"
    ranking: list[RaceEntry]


class YearAtGlance(BaseModel):
    year: int
    plays: int
    seconds: int
    top_artist: TopArtist | None = None
    top_track: TopTrack | None = None


class ListenerType(BaseModel):
    # fiel | explorador | ecletico | maratonista | notivago | madrugador
    kind: str
    top5_share: float
    discovery_share: float
    genres: int
    peak_hour: int | None = None
    night_share: float = 0.0


class FanRank(BaseModel):
    artist: str
    image_url: str | None = None
    rank: int
    listeners: int
    plays: int


class Twin(BaseModel):
    name: str
    similarity: float
    shared: list[str]


class Recap(BaseModel):
    kind: str
    year: int
    month: int | None = None
    title: str
    final: bool = True
    summary: Summary
    race: list[RaceStep] = []
    time_machine: list[YearAtGlance] = []
    listener: ListenerType | None = None
    fans: list[FanRank] = []
    twin: Twin | None = None
    # Retrospectiva da casa: quantas pessoas ouviram.
    listeners: int | None = None


def period(year: int, month: int | None, tz: str) -> tuple[datetime, datetime]:
    zone = ZoneInfo(tz)
    if month:
        start = datetime(year, month, 1, tzinfo=zone)
        end = datetime(year + (month == 12), month % 12 + 1, 1, tzinfo=zone)
    else:
        start = datetime(year, 1, 1, tzinfo=zone)
        end = datetime(year + 1, 1, 1, tzinfo=zone)
    return start, end


def title(year: int, month: int | None) -> str:
    return f"{MONTHS[month - 1].capitalize()} de {year}" if month else f"Seu {year}"


def available(now: datetime, year: int, month: int | None) -> tuple[bool, bool]:
    """(disponível, final) no instante [now] (no fuso da pessoa)."""
    if month:
        done = (year, month) < (now.year, now.month)
        return done, done
    if year < now.year:
        return True, True
    return year == now.year and now.month == 12, False


async def list_recaps(conn, user_id: uuid.UUID, tz: str) -> list[RecapInfo]:
    rows = await conn.fetch(
        f"""SELECT DISTINCT extract(year FROM h.played_at AT TIME ZONE {tz_sql(tz)})::int AS y,
                   extract(month FROM h.played_at AT TIME ZONE {tz_sql(tz)})::int AS m
            FROM play_history h WHERE h.user_id = $1 ORDER BY 1 DESC, 2 DESC""", user_id)
    now = datetime.now(ZoneInfo(tz))
    out: list[RecapInfo] = []
    for y in sorted({r["y"] for r in rows}, reverse=True):
        ok, final = available(now, y, None)
        if ok:
            out.append(RecapInfo(kind="year", year=y, title=title(y, None), final=final))
        for r in rows:
            if r["y"] == y and available(now, y, r["m"])[0]:
                out.append(RecapInfo(kind="month", year=y, month=r["m"], title=title(y, r["m"])))
    return out


async def race(conn, user_id: uuid.UUID, year: int, tz: str, top: list[str]) -> list[RaceStep]:
    """Plays acumulados dos 5 artistas do ano, mês a mês (a "corrida")."""
    if not top:
        return []
    start, end = period(year, None, tz)
    rows = await conn.fetch(
        f"""SELECT to_char(h.played_at AT TIME ZONE {tz_sql(tz)}, 'YYYY-MM') AS m,
                   min(main_artist(t.artist)) AS name, artist_key(t.artist) AS k, count(*) AS plays
            FROM play_history h JOIN tracks t ON t.id = h.track_id
            WHERE h.user_id = $1 AND h.played_at >= $2 AND h.played_at < $3
              AND artist_key(t.artist) = ANY($4)
            GROUP BY 1, 3 ORDER BY 1""",
        user_id, start, end, [a.lower() for a in top])
    names = {a.lower(): a for a in top}
    totals = {k: 0 for k in names}
    steps: list[RaceStep] = []
    months = sorted({r["m"] for r in rows})
    for m in months:
        for r in rows:
            if r["m"] == m:
                totals[r["k"]] += r["plays"]
        ranking = sorted(totals.items(), key=lambda kv: (-kv[1], names[kv[0]]))
        steps.append(RaceStep(month=m, ranking=[RaceEntry(name=names[k], plays=v) for k, v in ranking]))
    return steps


def listener_type(s: Summary) -> ListenerType:
    plays = max(s.totals.plays, 1)
    top5 = sum(a.plays for a in s.top_artists[:5]) / plays
    discovery = s.discoveries_count / max(s.totals.artists, 1)
    hours = {int(b.key): b.plays for b in s.by_hour}
    night = sum(v for h, v in hours.items() if h >= 22 or h < 5) / plays
    morning = sum(v for h, v in hours.items() if 5 <= h < 9) / plays
    peak = max(hours, key=hours.get) if hours else None
    per_day = s.totals.seconds / max(s.totals.days, 1)
    if top5 >= 0.6:
        kind = "fiel"
    elif discovery >= 0.4:
        kind = "explorador"
    elif night >= 0.3:
        kind = "notivago"
    elif morning >= 0.3:
        kind = "madrugador"
    elif per_day >= 3 * 3600:
        kind = "maratonista"
    else:
        kind = "ecletico"
    return ListenerType(kind=kind, top5_share=round(top5, 3), discovery_share=round(discovery, 3),
                        genres=len(s.top_genres), peak_hour=peak, night_share=round(night, 3))


async def time_machine(conn, user_id: uuid.UUID, year: int, tz: str) -> list[YearAtGlance]:
    """O ano da retrospectiva e os anteriores, lado a lado."""
    years = await conn.fetch(
        f"""SELECT DISTINCT extract(year FROM played_at AT TIME ZONE {tz_sql(tz)})::int AS y
            FROM play_history WHERE user_id = $1 ORDER BY 1""", user_id)
    out = []
    for r in years:
        y = r["y"]
        if y > year:
            continue
        start, end = period(y, None, tz)
        s = await stats.summary(conn, Scope(user_id), start, end, tz, Filters(), limit=1, compare=False)
        out.append(YearAtGlance(
            year=y, plays=s.totals.plays, seconds=s.totals.seconds,
            top_artist=s.top_artists[0] if s.top_artists else None,
            top_track=s.top_tracks[0] if s.top_tracks else None))
    return out


async def fans(conn, user_id: uuid.UUID, start: datetime, end: datetime,
               top: list[TopArtist]) -> list[FanRank]:
    """A posição da pessoa entre quem ouviu cada um dos seus 5 artistas."""
    out = []
    for a in top[:5]:
        rows = await conn.fetch(
            """SELECT h.user_id, count(*) AS plays FROM play_history h
               JOIN tracks t ON t.id = h.track_id
               WHERE artist_key(t.artist) = lower($1) AND h.played_at >= $2 AND h.played_at < $3
               GROUP BY h.user_id ORDER BY plays DESC""", a.name, start, end)
        rank = next((i + 1 for i, r in enumerate(rows) if r["user_id"] == user_id), None)
        if rank:
            out.append(FanRank(artist=a.name, image_url=a.image_url, rank=rank,
                               listeners=len(rows), plays=rows[rank - 1]["plays"]))
    return out


async def twin(conn, user_id: uuid.UUID, start: datetime, end: datetime) -> Twin | None:
    """Quem do servidor tem o gosto mais parecido no período (cosseno das
    reproduções por artista)."""
    rows = await conn.fetch(
        """SELECT h.user_id, artist_key(t.artist) AS k, min(main_artist(t.artist)) AS name,
                  count(*) AS plays
           FROM play_history h JOIN tracks t ON t.id = h.track_id
           JOIN users u ON u.id = h.user_id AND u.disabled_at IS NULL
           WHERE h.played_at >= $1 AND h.played_at < $2
           GROUP BY 1, 2""", start, end)
    vectors: dict = {}
    names: dict[str, str] = {}
    for r in rows:
        vectors.setdefault(r["user_id"], {})[r["k"]] = r["plays"]
        names[r["k"]] = r["name"]
    mine = vectors.get(user_id)
    if not mine:
        return None

    def norm(v):
        return math.sqrt(sum(x * x for x in v.values()))

    best, best_sim = None, 0.0
    for other, vec in vectors.items():
        if other == user_id:
            continue
        dot = sum(mine[k] * vec.get(k, 0) for k in mine)
        sim = dot / (norm(mine) * norm(vec)) if dot else 0.0
        if sim > best_sim:
            best, best_sim = other, sim
    if best is None:
        return None
    shared = sorted((k for k in mine if k in vectors[best]),
                    key=lambda k: -(mine[k] + vectors[best][k]))[:5]
    person = await conn.fetchval(
        "SELECT coalesce(nullif(name, ''), username) FROM users WHERE id = $1", best)
    return Twin(name=person or "Alguém", similarity=round(best_sim, 3),
                shared=[names[k] for k in shared])


async def build(conn, user_id: uuid.UUID, year: int, month: int | None, tz: str) -> Recap:
    start, end = period(year, month, tz)
    now = datetime.now(ZoneInfo(tz))
    _, final = available(now, year, month)
    s = await stats.summary(conn, Scope(user_id), start, end, tz, Filters(), limit=100)
    recap = Recap(kind="month" if month else "year", year=year, month=month,
                  title=title(year, month), final=final, summary=s)
    if s.totals.plays == 0:
        return recap
    recap.listener = listener_type(s)
    recap.fans = await fans(conn, user_id, start, end, s.top_artists)
    recap.twin = await twin(conn, user_id, start, end)
    if not month:
        recap.race = await race(conn, user_id, year, tz, [a.name for a in s.top_artists[:5]])
        recap.time_machine = await time_machine(conn, user_id, year, tz)
    return recap


async def household(conn, year: int, month: int | None, tz: str) -> Recap:
    """Retrospectiva do servidor todo: o que a casa mais ouviu."""
    start, end = period(year, month, tz)
    now = datetime.now(ZoneInfo(tz))
    _, final = available(now, year, month)
    s = await stats.summary(conn, Scope(None), start, end, tz, Filters(), limit=50)
    listeners = await conn.fetchval(
        "SELECT count(DISTINCT user_id) FROM play_history WHERE played_at >= $1 AND played_at < $2",
        start, end)
    label = f"{MONTHS[month - 1].capitalize()} de {year}" if month else str(year)
    return Recap(kind="month" if month else "year", year=year, month=month,
                 title=f"A casa em {label}", final=final, summary=s, listeners=listeners)
