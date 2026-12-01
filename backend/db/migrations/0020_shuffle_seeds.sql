-- migrate:up

-- Modo seed do aleatório: cada vez que o aleatório começa numa playlist ou
-- num álbum, o app sorteia uma seed (64 bits, 16 hex) que define a ordem.
-- Guardadas por usuário para "tocar de novo" e ver o que tocou. Somem 30
-- dias depois do último uso, exceto as favoritas (app/shuffle/routes.py).
CREATE TABLE shuffle_seeds (
    user_id      uuid        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    seed         text        NOT NULL CHECK (seed ~ '^[0-9a-f]{16}$'),
    origin_kind  text        NOT NULL CHECK (origin_kind IN ('playlist', 'album')),
    -- Playlist: o id. Álbum: "<provider>:<id do álbum>".
    origin_id    text        NOT NULL,
    origin_name  text        NOT NULL DEFAULT '',
    started_at   timestamptz NOT NULL DEFAULT now(),
    last_used_at timestamptz NOT NULL DEFAULT now(),
    favorite     boolean     NOT NULL DEFAULT false,
    PRIMARY KEY (user_id, seed)
);

CREATE INDEX idx_shuffle_seeds_recent ON shuffle_seeds (user_id, last_used_at DESC);
CREATE INDEX idx_shuffle_seeds_expire ON shuffle_seeds (last_used_at) WHERE NOT favorite;

-- De qual seed veio cada reprodução ("o que tocou nesta seed").
ALTER TABLE play_history ADD COLUMN shuffle_seed text;

CREATE INDEX idx_play_history_seed ON play_history (user_id, shuffle_seed, played_at)
    WHERE shuffle_seed IS NOT NULL;

-- migrate:down

DROP INDEX idx_play_history_seed;
ALTER TABLE play_history DROP COLUMN shuffle_seed;
DROP TABLE shuffle_seeds;
