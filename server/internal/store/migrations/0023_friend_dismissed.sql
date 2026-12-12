ALTER TABLE potential_friends
ADD COLUMN IF NOT EXISTS a_dismissed_at TIMESTAMPTZ,
ADD COLUMN IF NOT EXISTS b_dismissed_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS pot_friends_open_a_idx ON potential_friends (acq_a)
WHERE
    a_dismissed_at IS NULL;

CREATE INDEX IF NOT EXISTS pot_friends_open_b_idx ON potential_friends (acq_b)
WHERE
    b_dismissed_at IS NULL;