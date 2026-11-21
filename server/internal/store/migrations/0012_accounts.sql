ALTER TABLE users
ADD COLUMN IF NOT EXISTS handle TEXT NOT NULL DEFAULT '';

ALTER TABLE users
ADD COLUMN IF NOT EXISTS password_hash TEXT NOT NULL DEFAULT '';

ALTER TABLE users
ADD COLUMN IF NOT EXISTS anon_name TEXT NOT NULL DEFAULT '';

ALTER TABLE users
ADD COLUMN IF NOT EXISTS is_admin BOOLEAN NOT NULL DEFAULT false;

CREATE UNIQUE INDEX IF NOT EXISTS user_handle_idx ON users (lower(handle))
WHERE
    handle <> '';

CREATE TABLE IF NOT EXISTS
    user_sessions (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid (),
        user_id UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        token_hash TEXT NOT NULL UNIQUE,
        device TEXT NOT NULL DEFAULT '',
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        last_seen TIMESTAMPTZ NOT NULL DEFAULT now(),
        revoked_at TIMESTAMPTZ
    );

CREATE INDEX IF NOT EXISTS user_sessions_user_idx ON user_sessions (user_id);

INSERT INTO
    user_sessions (user_id, token_hash, device)
SELECT
    id,
    token_hash,
    'legacy'
FROM
    users ON CONFLICT (token_hash)
DO NOTHING;

ALTER TABLE users
DROP COLUMN IF EXISTS token_hash;

CREATE TABLE IF NOT EXISTS
    notifications (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid (),
        user_id UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL DEFAULT '',
        data JSONB NOT NULL DEFAULT ('{}'::jsonb),
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        read_at TIMESTAMPTZ
    );

CREATE INDEX IF NOT EXISTS notifications_unread_idx ON notifications (user_id, created_at DESC)
WHERE
    read_at IS NULL;

ALTER TABLE street_images
ADD COLUMN IF NOT EXISTS creator_user_id UUID REFERENCES users (id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS
    admin_audit (
        id BIGSERIAL PRIMARY KEY,
        actor_id UUID REFERENCES users (id) ON DELETE SET NULL,
        target_id UUID REFERENCES users (id) ON DELETE SET NULL,
        action TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
    );