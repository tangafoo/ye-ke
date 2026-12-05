CREATE TABLE IF NOT EXISTS
    grievances (
        id BIGSERIAL PRIMARY KEY,
        user_id UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        ticket_id TEXT NOT NULL,
        host TEXT NOT NULL,
        subject TEXT NOT NULL DEFAULT '',
        municipal TEXT NOT NULL DEFAULT '',
        location TEXT NOT NULL DEFAULT '',
        lat DOUBLE PRECISION,
        lng DOUBLE PRECISION,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        UNIQUE (user_id, ticket_id)
    );

CREATE INDEX IF NOT EXISTS grievances_user_day_idx ON grievances (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS grievances_municipal_idx ON grievances (municipal);