-- 0017: personal data for grievance pre-fill. Nullable so "unset" is NULL and
-- the profile row only appears once something is actually saved. These columns
-- are PII (NRIC / passport / phone / email): they are selected ONLY by the
-- own-scoped /me/personal-data endpoint, never by profile or any shared query.
ALTER TABLE users ADD COLUMN IF NOT EXISTS ic TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS passport_no TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS email TEXT;
