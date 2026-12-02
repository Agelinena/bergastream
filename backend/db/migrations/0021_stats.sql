-- migrate:up

-- Estatísticas e retrospectivas (app/stats).

-- Segundos realmente ouvidos (a partir da 0.10). Nulo nas reproduções
-- antigas: as estatísticas usam a duração da faixa e marcam "aprox.".
ALTER TABLE play_history ADD COLUMN listened_seconds integer
    CHECK (listened_seconds IS NULL OR listened_seconds >= 0);

-- Músicas puladas antes de contar como ouvidas (30 s ou a metade). Ficam
-- fora de play_history para não entrar em nenhuma contagem de reprodução.
CREATE TABLE play_skips (
    id               bigserial PRIMARY KEY,
    user_id          uuid        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    track_id         uuid        NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
    client_id        uuid        NOT NULL UNIQUE,
    skipped_at       timestamptz NOT NULL,
    listened_seconds integer     NOT NULL DEFAULT 0,
    playlist_id      uuid REFERENCES playlists(id) ON DELETE SET NULL
);

CREATE INDEX idx_play_skips_user_time ON play_skips (user_id, skipped_at DESC);

-- Ano do primeiro lançamento (MusicBrainz; o Deezer de reserva), preenchido
-- aos poucos para as faixas ouvidas.
ALTER TABLE tracks
    ADD COLUMN release_year smallint CHECK (release_year IS NULL OR release_year BETWEEN 1900 AND 2100),
    ADD COLUMN enriched_at  timestamptz;

-- Gêneros (tags do Last.fm) e foto (Deezer) do artista principal, em cache.
CREATE TABLE artist_tags (
    artist_key text        PRIMARY KEY,
    artist     text        NOT NULL,
    tags       text[]      NOT NULL DEFAULT '{}',
    image_url  text,
    fetched_at timestamptz NOT NULL DEFAULT now()
);

-- Artista principal de uma faixa: sem "feat."/"ft." e sem os convidados
-- depois da vírgula ("Anitta, Pedro Sampaio" → "Anitta").
CREATE FUNCTION main_artist(artist text) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT btrim(split_part(
        regexp_replace(artist, '\s*[\(\[]?\s*(feat\.?|ft\.?|featuring)\s.*$', '', 'i'),
        ', ', 1))
$$;

-- Chave para juntar variações de caixa e espaço do mesmo artista.
CREATE FUNCTION artist_key(artist text) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT lower(main_artist(artist))
$$;

-- migrate:down

DROP FUNCTION artist_key(text);
DROP FUNCTION main_artist(text);
DROP TABLE artist_tags;
ALTER TABLE tracks DROP COLUMN enriched_at, DROP COLUMN release_year;
DROP TABLE play_skips;
ALTER TABLE play_history DROP COLUMN listened_seconds;
