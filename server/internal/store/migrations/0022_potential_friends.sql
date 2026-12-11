CREATE TABLE IF NOT EXISTS
    potential_friends (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid (),
        acq_a UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        acq_b UUID NOT NULL REFERENCES users (id) ON DELETE CASCADE,
        ping_a UUID NOT NULL REFERENCES pings (id) ON DELETE CASCADE,
        ping_b UUID NOT NULL REFERENCES pings (id) ON DELETE CASCADE,
        distance_m DOUBLE PRECISION NOT NULL DEFAULT 0,
        match_count INT NOT NULL DEFAULT 1,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        last_matched_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        a_expires_at TIMESTAMPTZ NOT NULL,
        b_expires_at TIMESTAMPTZ NOT NULL,
        a_accepted_at TIMESTAMPTZ,
        b_accepted_at TIMESTAMPTZ,
        a_declined_at TIMESTAMPTZ,
        b_declined_at TIMESTAMPTZ,
        CHECK (acq_a < acq_b),
        UNIQUE (acq_a, acq_b)
    );

CREATE INDEX IF NOT EXISTS potential_friends_acq_b_idx ON potential_friends (acq_b);

CREATE INDEX IF NOT EXISTS potential_friends_expiry_idx ON potential_friends (a_expires_at, b_expires_at);