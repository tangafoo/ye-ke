-- 0018: full name joins the own-scoped personal-data block for grievance pre-fill.
ALTER TABLE users ADD COLUMN IF NOT EXISTS full_name TEXT;
