CREATE TABLE IF NOT EXISTS
    friends (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid (),
        acq_a UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        acq_b UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        CHECK (acq_a < acq_b),
        UNIQUE (acq_a, acq_b)
    );

CREATE INDEX IF NOT EXISTS friends_acq_b_idx ON friends (acq_b);

ALTER TABLE pings
ADD COLUMN IF NOT EXISTS cell TEXT NOT NULL DEFAULT '';

ALTER TABLE pings
ADD COLUMN IF NOT EXISTS area TEXT NOT NULL DEFAULT '';

ALTER TABLE pings
ADD COLUMN IF NOT EXISTS photo_id UUID REFERENCES street_images (id) ON DELETE SET NULL;

ALTER TABLE pings
ADD COLUMN IF NOT EXISTS image_url TEXT NOT NULL DEFAULT '';

ALTER TABLE pings
ADD COLUMN IF NOT EXISTS thumb_url TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS pings_photo_idx ON pings (photo_id)
WHERE
    photo_id IS NOT NULL;

ALTER TABLE pings
ADD COLUMN IF NOT EXISTS friendship_id UUID REFERENCES friends (id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS pings_cell_idx ON pings (cell);

CREATE INDEX IF NOT EXISTS pings_friend_idx ON pings (friendship_id)
WHERE
    friendship_id IS NOT NULL;