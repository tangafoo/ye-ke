CREATE TABLE IF NOT EXISTS
    geo_cells (
        cell TEXT PRIMARY KEY,
        street TEXT,
        area TEXT NOT NULL DEFAULT '',
        state TEXT NOT NULL DEFAULT '',
        state_code TEXT NOT NULL DEFAULT '',
        localities JSONB NOT NULL DEFAULT '[]',
        fetched_at TIMESTAMPTZ NOT NULL DEFAULT now()
    );