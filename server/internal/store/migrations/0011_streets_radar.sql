CREATE TABLE
    IF NOT EXISTS osm_cells (
        cell TEXT PRIMARY KEY,
        features JSONB NOT NULL,
        areas JSONB NOT NULL,
        fetched_at TIMESTAMPTZ NOT NULL DEFAULT now ()
    );

CREATE TABLE
    IF NOT EXISTS streets (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid (),
        cell TEXT NOT NULL,
        name TEXT NOT NULL,
        name_key TEXT NOT NULL,
        lat DOUBLE PRECISION NOT NULL,
        lng DOUBLE PRECISION NOT NULL,
        road TEXT NOT NULL DEFAULT '',
        score DOUBLE PRECISION NOT NULL DEFAULT 0,
        stats JSONB NOT NULL DEFAULT '{}',
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now (),
        UNIQUE (cell, name_key)
    );

CREATE INDEX IF NOT EXISTS streets_latlng_idx ON streets (lat, lng);

CREATE TABLE
    IF NOT EXISTS user_reveals (
        user_id UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        kind TEXT NOT NULL,
        item_id UUID NOT NULL,
        revealed_at TIMESTAMPTZ NOT NULL DEFAULT now (),
        PRIMARY KEY (user_id, kind, item_id)
    );