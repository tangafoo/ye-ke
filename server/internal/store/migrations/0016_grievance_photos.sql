CREATE TABLE IF NOT EXISTS
    grievance_photos (
        id BIGSERIAL PRIMARY KEY,
        user_id UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        session_id TEXT NOT NULL DEFAULT '',
        image_url TEXT NOT NULL,
        thumb_url TEXT NOT NULL,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
    );

CREATE INDEX IF NOT EXISTS grievance_photos_user_day_idx ON grievance_photos (user_id, created_at DESC);
