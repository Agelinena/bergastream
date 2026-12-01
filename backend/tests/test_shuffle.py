"""Testes do modo seed do aleatório (/api/shuffle-seeds).

Uso: docker compose exec -T api python tests/test_shuffle.py
"""
from __future__ import annotations

import asyncio
import secrets
import sys
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent))

import httpx

from app.auth import repository as auth_repo
from app.auth.security import create_access_token, hash_password
from app.core.db import close_pool, create_pool
from app.core.redis import close_redis, get_redis
from app.main import app

P = F = 0


def ok(a, b, m=""):
    global P, F
    if a == b:
        P += 1
        print(f"  OK {m}")
    else:
        F += 1
        print(f"  FAIL {m}: {a!r} != {b!r}")


async def main():
    pool = await create_pool()
    await get_redis()
    tag = secrets.token_hex(3)
    user = await auth_repo.create_user(pool, f"t_seed_{tag}", hash_password("x" * 12))
    other = await auth_repo.create_user(pool, f"t_seed2_{tag}", hash_password("x" * 12))
    h = {"Authorization": f"Bearer {create_access_token(str(user['id']), False)}"}
    h2 = {"Authorization": f"Bearer {create_access_token(str(other['id']), False)}"}
    tids = []
    for i in range(3):
        tid = await pool.fetchval(
            "INSERT INTO tracks (title, artist, duration_seconds) VALUES ($1, 'Banda', 200) RETURNING id",
            f"Seed {i} {tag}")
        await pool.execute(
            "INSERT INTO external_ids (track_id, provider, external_id) VALUES ($1,'spotify',$2)",
            tid, f"s{tag}{i}")
        tids.append(tid)

    seed = secrets.token_hex(8)
    origin = {"origin_kind": "playlist", "origin_id": "p-123", "origin_name": "Roadtrip"}

    def play(i, when, shuffle=None):
        body = {"client_id": str(uuid.uuid4()), "played_at": when.isoformat(),
                "track": {"provider": "spotify", "external_id": f"s{tag}{i}",
                          "title": "x", "artist": "y"}}
        if shuffle:
            body["shuffle"] = shuffle
        return body

    now = datetime.now(timezone.utc)
    try:
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t") as c:
            print("=== registrar e listar ===")
            r = await c.put(f"/api/shuffle-seeds/{seed}", json=origin, headers=h)
            ok(r.status_code, 200, "aleatório começou: registra a seed")
            ok((r.json()["origin_name"], r.json()["plays"], r.json()["favorite"]),
               ("Roadtrip", 0, False), "origem, sem reproduções, não favorita")
            ok((await c.put("/api/shuffle-seeds/XYZ", json=origin, headers=h)).status_code, 422,
               "seed inválida")
            ok((await c.put(f"/api/shuffle-seeds/{seed}", json=origin)).status_code, 401, "exige login")

            print("=== reproduções da seed (também pela fila offline) ===")
            sh = {"seed": seed, **origin}
            r = await c.post("/api/history", json={"plays": [
                play(2, now - timedelta(minutes=5), sh), play(0, now - timedelta(minutes=2), sh),
                play(1, now)]}, headers=h)
            ok(r.json()["accepted"], 3, "registra")
            offline = secrets.token_hex(8)
            await c.post("/api/history", json={"plays": [
                play(1, now - timedelta(hours=1), {"seed": offline, "origin_kind": "album",
                                                   "origin_id": "deezer:42", "origin_name": "Disco"})]},
                headers=h)
            seeds = (await c.get("/api/shuffle-seeds", headers=h)).json()
            ok({s["seed"]: s["plays"] for s in seeds}, {seed: 2, offline: 1},
               "seed criada também por uma reprodução (offline)")
            plays = (await c.get(f"/api/shuffle-seeds/{seed}/plays", headers=h)).json()
            ok([p["title"] for p in plays], [f"Seed 2 {tag}", f"Seed 0 {tag}"],
               "o que tocou na seed, na ordem")
            ok(plays[0]["provider"], "spotify", "com provider para tocar")
            ok((await c.get("/api/shuffle-seeds", headers=h2)).json(), [], "outra pessoa não vê")
            ok((await c.get(f"/api/shuffle-seeds/{seed}/plays", headers=h2)).json(), [],
               "nem as reproduções")

            print("=== 30 dias e favoritas ===")
            old_fav, old = secrets.token_hex(8), secrets.token_hex(8)
            for s_ in (old_fav, old):
                await c.put(f"/api/shuffle-seeds/{s_}", json=origin, headers=h)
            r = await c.patch(f"/api/shuffle-seeds/{old_fav}", json={"favorite": True}, headers=h)
            ok(r.json()["favorite"], True, "favoritar")
            await c.post("/api/history", json={"plays": [play(0, now, {"seed": old, **origin})]}, headers=h)
            await pool.execute(
                "UPDATE shuffle_seeds SET last_used_at = now() - interval '31 days' WHERE seed = ANY($1)",
                [old_fav, old])
            seeds = (await c.get("/api/shuffle-seeds", headers=h)).json()
            ok(sorted(s["seed"] for s in seeds), sorted([seed, offline, old_fav]),
               "a não favorita parada há 31 dias some; a favorita fica")
            ok(seeds[0]["seed"], old_fav, "favoritas primeiro")
            ok(await pool.fetchval("SELECT count(*) FROM play_history WHERE shuffle_seed = $1", old), 0,
               "a reprodução solta a seed expirada")
            ok((await c.patch(f"/api/shuffle-seeds/{old}", json={"favorite": True}, headers=h)).status_code,
               404, "favoritar a expirada: não existe")

            print("=== tocar de novo e apagar ===")
            await pool.execute(
                "UPDATE shuffle_seeds SET last_used_at = now() - interval '20 days' WHERE seed = $1", seed)
            r = await c.put(f"/api/shuffle-seeds/{seed}", json={**origin, "origin_name": "Roadtrip 2"},
                            headers=h)
            used = datetime.fromisoformat(r.json()["last_used_at"])
            ok(now - used < timedelta(minutes=1), True, "tocar de novo renova os 30 dias")
            ok(r.json()["origin_name"], "Roadtrip 2", "o nome acompanha a playlist")
            ok((await c.delete(f"/api/shuffle-seeds/{seed}", headers=h)).status_code, 204, "apagar")
            ok(seed in [s["seed"] for s in (await c.get("/api/shuffle-seeds", headers=h)).json()], False,
               "some da lista")
            ok(await pool.fetchval("SELECT count(*) FROM play_history WHERE shuffle_seed = $1", seed), 0,
               "e das reproduções (o histórico continua)")
            ok(await pool.fetchval("SELECT count(*) FROM play_history WHERE user_id = $1", user["id"]) >= 5,
               True, "reproduções mantidas")
    finally:
        await pool.execute("DELETE FROM users WHERE id = ANY($1)", [user["id"], other["id"]])
        await pool.execute("DELETE FROM external_ids WHERE track_id = ANY($1)", tids)
        await pool.execute("DELETE FROM tracks WHERE id = ANY($1)", tids)
        await close_redis()
        await close_pool()
    print(f"\n{P} OK, {F} FAIL")
    sys.exit(1 if F else 0)


if __name__ == "__main__":
    asyncio.run(main())
