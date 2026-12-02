"""Testes das estatísticas e retrospectivas (/api/me/statistics, /api/me/recap...).

Uso: docker compose exec -T api python tests/test_stats.py
"""
from __future__ import annotations

import asyncio
import secrets
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent))

import httpx

from app.auth import repository as auth_repo
from app.auth.security import create_access_token, hash_password
from app.core.db import close_pool, create_pool
from app.core.redis import close_redis, get_redis
from app.main import app
from app.stats.enrich import clean_tags
from app.stats.service import longest_streak

P = F = 0


def ok(a, b, m=""):
    global P, F
    if a == b:
        P += 1
        print(f"  OK {m}")
    else:
        F += 1
        print(f"  FAIL {m}: {a!r} != {b!r}")


def at(y, m, d, h=15):
    # 15h UTC = 12h em São Paulo: o dia é o mesmo nos dois fusos.
    return datetime(y, m, d, h, tzinfo=timezone.utc)


async def main():
    pool = await create_pool()
    await get_redis()
    tag = secrets.token_hex(3)
    me = await auth_repo.create_user(pool, f"t_st_{tag}", hash_password("x" * 12))
    other = await auth_repo.create_user(pool, f"t_st2_{tag}", hash_password("x" * 12))
    await pool.execute("UPDATE users SET name = 'Marina Teste' WHERE id = $1", other["id"])
    h = {"Authorization": f"Bearer {create_access_token(str(me['id']), False)}"}
    h2 = {"Authorization": f"Bearer {create_access_token(str(other['id']), False)}"}
    A, B, C = f"Banda A {tag}", f"Banda B {tag}", f"Banda C {tag}"
    # (título, artista, álbum, duração, ano)
    spec = [
        ("Um", A, "Disco A", 200, 1985),
        ("Dois", f"{A} feat. Convidado", "Disco A", 100, 1995),
        ("Três", B, "Disco B", 300, 2015),
        ("Quatro", C, "", 240, None),
    ]
    tids = []
    for i, (title, artist, album, secs, year) in enumerate(spec):
        tid = await pool.fetchval(
            """INSERT INTO tracks (title, artist, album, duration_seconds, release_year, enriched_at)
               VALUES ($1, $2, nullif($3, ''), $4, $5, now()) RETURNING id""",
            f"{title} {tag}", artist, album, secs, year)
        await pool.execute(
            "INSERT INTO external_ids (track_id, provider, external_id) VALUES ($1, 'spotify', $2)",
            tid, f"st{tag}{i}")
        tids.append(tid)
    for artist, tags in ((A, ["rock", "pop rock"]), (B, ["mpb"])):
        await pool.execute(
            "INSERT INTO artist_tags (artist_key, artist, tags, image_url) VALUES (lower($1), $1, $2, $3)",
            artist, tags, f"https://img/{artist}.jpg")
    plist = await pool.fetchval(
        "INSERT INTO playlists (user_id, name) VALUES ($1, 'Estrada') RETURNING id", me["id"])

    async def play(user, i, when, listened=None, playlist=None):
        await pool.execute(
            """INSERT INTO play_history (user_id, track_id, client_id, played_at, listened_seconds,
                                         playlist_id) VALUES ($1, $2, $3, $4, $5, $6)""",
            user["id"], tids[i], uuid.uuid4(), when, listened, playlist)

    # 2024: só a Banda C (para "descobertas" e a máquina do tempo).
    await play(me, 3, at(2024, 6, 1))
    # 2025: A em jan, fev (3 dias seguidos), B em mar, C em dez.
    await play(me, 0, at(2025, 1, 10), playlist=plist)
    await play(me, 0, at(2025, 2, 1), listened=50)
    await play(me, 1, at(2025, 2, 2))
    await play(me, 0, at(2025, 2, 3))
    await play(me, 2, at(2025, 3, 5), playlist=plist)
    await play(me, 2, at(2025, 3, 5, 18))
    await play(me, 3, at(2025, 12, 20))
    await pool.execute(
        """INSERT INTO play_skips (user_id, track_id, client_id, skipped_at, listened_seconds)
           VALUES ($1, $2, $3, $4, 8)""", me["id"], tids[3], uuid.uuid4(), at(2025, 3, 6))
    # A outra pessoa: B muito, A um pouco.
    for d in range(1, 6):
        await play(other, 2, at(2025, 4, d))
    await play(other, 0, at(2025, 4, 9))

    try:
        print("=== unidades ===")
        ok(clean_tags(["Rock", "seen live", "80s", "MPB", "2010"]), ["rock", "mpb"], "tags que não são gênero")
        from datetime import date
        ok(longest_streak([date(2025, 2, 1), date(2025, 2, 2), date(2025, 2, 3), date(2025, 2, 9)]), 3,
           "maior sequência")
        ok(await pool.fetchval("SELECT main_artist('Anitta, Pedro Sampaio feat. X')"), "Anitta",
           "artista principal")

        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t") as c:
            print("=== estatísticas de um período ===")
            q = {"from": "2025-01-01", "to": "2025-12-31", "tz": "America/Sao_Paulo"}
            s = (await c.get("/api/me/statistics", params=q, headers=h)).json()
            t = s["totals"]
            ok((t["plays"], t["tracks"], t["artists"], t["albums"], t["skips"]), (7, 4, 3, 2, 1),
               "reproduções, músicas, artistas (sem o convidado), álbuns, pulos")
            ok(t["seconds"], 200 + 50 + 100 + 200 + 300 + 300 + 240, "tempo: real quando há, senão a duração")
            ok(t["estimated"], True, "marcado como aproximado")
            ok(t["days"], 6, "dias com música")
            ok([(a["name"], a["plays"]) for a in s["top_artists"]], [(A, 4), (B, 2), (C, 1)],
               "artistas juntam o feat.")
            ok(s["top_artists"][0]["image_url"], f"https://img/{A}.jpg", "foto do artista")
            ok(s["top_tracks"][0]["title"], f"Um {tag}", "música mais tocada")
            ok(s["top_albums"][0]["title"], "Disco A", "álbum mais tocado")
            ok([(p["name"], p["plays"]) for p in s["top_playlists"]], [("Estrada", 2)], "playlists")
            ok(sorted(g["name"] for g in s["top_genres"]), ["mpb", "pop rock", "rock"], "gêneros pelos artistas")
            ok(s["top_genres"][0]["plays"], 4, "o gênero mais ouvido")
            ok([b["key"] for b in s["by_month"]], ["2025-01", "2025-02", "2025-03", "2025-12"], "por mês")
            ok(s["streak_days"], 3, "dias seguidos")
            ok(s["biggest_day"]["key"], "2025-03-05", "dia em que mais ouviu")
            ok(s["first"]["track"]["title"], f"Um {tag}", "primeira música do período")
            ok(sorted(a["name"] for a in s["discoveries"]), sorted([A, B]),
               "descobertas: C já tinha tocado em 2024")
            ok([b["key"] for b in s["decades"]["buckets"]], ["1980s", "1990s", "2010s"], "décadas")
            ok(s["decades"]["median_year"], 1985, "ano do meio")
            ok(s["previous"]["plays"], 1, "comparação com o período anterior (2024)")
            ok(16 in [int(b["key"]) for b in s["by_hour"]], False, "hora no fuso (15h UTC = 12h)")
            ok(12 in [int(b["key"]) for b in s["by_hour"]], True, "meio-dia em São Paulo")

            print("=== filtros ===")
            f = (await c.get("/api/me/statistics", params={**q, "artist": A.upper()}, headers=h)).json()
            ok(f["totals"]["plays"], 4, "por artista (sem caixa, com o feat.)")
            f = (await c.get("/api/me/statistics", params={**q, "playlist_id": str(plist)}, headers=h)).json()
            ok(f["totals"]["plays"], 2, "por playlist")
            f = (await c.get("/api/me/statistics", params={**q, "album": "disco a"}, headers=h)).json()
            ok(f["totals"]["plays"], 4, "por álbum")
            ok((await c.get("/api/me/statistics", params={**q, "tz": "Marte/Base"}, headers=h)).status_code,
               422, "fuso inválido")
            ok((await c.get("/api/me/statistics", params=q)).status_code, 401, "exige login")

            print("=== retrospectivas ===")
            lst = (await c.get("/api/me/recaps", params={"tz": "America/Sao_Paulo"}, headers=h)).json()
            ok(any(r["kind"] == "year" and r["year"] == 2025 and r["final"] for r in lst), True,
               "anual de 2025 disponível e final")
            ok(sum(1 for r in lst if r["kind"] == "month" and r["year"] == 2025), 4, "uma por mês ouvido")
            r = (await c.get("/api/me/recap/2025", params={"tz": "America/Sao_Paulo"}, headers=h)).json()
            ok(r["title"], "Seu 2025", "título")
            ok([e["name"] for e in r["race"][-1]["ranking"]][:2], [A, B], "corrida: final")
            ok(r["race"][0]["ranking"][0], {"name": A, "plays": 1}, "corrida: janeiro")
            ok(r["listener"]["kind"] in {"fiel", "explorador", "ecletico", "notivago", "madrugador",
                                         "maratonista"}, True, "tipo de ouvinte")
            ok([y["year"] for y in r["time_machine"]], [2024, 2025], "máquina do tempo")
            ok(r["time_machine"][0]["top_artist"]["name"], C, "2024: artista do ano")
            fans = {x["artist"]: (x["rank"], x["listeners"]) for x in r["fans"]}
            ok(fans[A], (1, 2), "fã nº 1 de A, entre 2")
            ok(fans[B], (2, 2), "fã nº 2 de B")
            ok((r["twin"]["name"], r["twin"]["shared"][:1]), ("Marina Teste", [B]), "gêmeo musical")
            m = (await c.get("/api/me/recap/2025/2", headers=h)).json()
            ok((m["title"], m["summary"]["totals"]["plays"]), ("Fevereiro de 2025", 3), "mensal")
            ok((await c.get("/api/me/recap/2999/1", headers=h)).status_code, 404, "futuro: não saiu")
            ok((await c.get("/api/me/recap/2025/13", headers=h)).status_code, 422, "mês inválido")

            print("=== casa ===")
            hh = (await c.get("/api/server/recap/2025", headers=h2)).json()
            ok(hh["listeners"] >= 2, True, "quantas pessoas ouviram")
            ok(hh["summary"]["totals"]["plays"] >= 13, True, "todas as reproduções")

            print("=== playlist Top 100 ===")
            r = await c.post("/api/me/recap/2025/playlist", headers=h)
            ok((r.status_code, r.json()["name"], r.json()["tracks"]), (200, "Top 4 de 2025", 4), "criada")
            first = await pool.fetchval(
                """SELECT t.title FROM playlist_tracks pt JOIN tracks t ON t.id = pt.track_id
                   WHERE pt.playlist_id = $1 ORDER BY pt.position LIMIT 1""", uuid.UUID(r.json()["id"]))
            ok(first, f"Um {tag}", "na ordem das mais ouvidas")

            print("=== tempo real e pulos (pelo app) ===")
            cid = str(uuid.uuid4())
            body = {"client_id": cid, "played_at": at(2025, 5, 1).isoformat(), "listened_seconds": 30,
                    "track": {"provider": "spotify", "external_id": f"st{tag}0", "title": "x", "artist": "y"}}
            ok((await c.post("/api/history", json={"plays": [body]}, headers=h)).json()["accepted"], 1,
               "ao contar (30 s)")
            r = await c.post("/api/history", json={"plays": [{**body, "listened_seconds": 190}]}, headers=h)
            ok(r.json(), {"accepted": 0, "duplicates": 1}, "ao sair: mesmo client_id")
            ok(await pool.fetchval("SELECT listened_seconds FROM play_history WHERE client_id = $1",
                                   uuid.UUID(cid)), 190, "atualiza o tempo")
            r = await c.post("/api/history", json={"plays": [{**body, "listened_seconds": 5}]}, headers=h)
            ok(await pool.fetchval("SELECT listened_seconds FROM play_history WHERE client_id = $1",
                                   uuid.UUID(cid)), 190, "nunca diminui")
            r = await c.post("/api/history", json={"plays": [{**body, "listened_seconds": 999}]}, headers=h2)
            ok(await pool.fetchval("SELECT listened_seconds FROM play_history WHERE client_id = $1",
                                   uuid.UUID(cid)), 190, "outra pessoa não mexe")
            skip = {**body, "client_id": str(uuid.uuid4()), "skipped": True, "listened_seconds": 7}
            ok((await c.post("/api/history", json={"plays": [skip]}, headers=h)).json()["accepted"], 1,
               "pulo registrado")
            ok(await pool.fetchval("SELECT count(*) FROM play_history WHERE client_id = $1",
                                   uuid.UUID(skip["client_id"])), 0, "pulo não conta como reprodução")
    finally:
        await pool.execute("DELETE FROM users WHERE id = ANY($1)", [me["id"], other["id"]])
        await pool.execute("DELETE FROM artist_tags WHERE artist = ANY($1)", [A, B])
        await pool.execute("DELETE FROM playlist_tracks WHERE track_id = ANY($1)", tids)
        await pool.execute("DELETE FROM external_ids WHERE track_id = ANY($1)", tids)
        await pool.execute("DELETE FROM tracks WHERE id = ANY($1)", tids)
        await close_redis()
        await close_pool()
    print(f"\n{P} OK, {F} FAIL")
    sys.exit(1 if F else 0)


if __name__ == "__main__":
    asyncio.run(main())
