-- 0019: keep the full grievance record, not just the map pin. Existing rows get
-- empty strings so the NOT NULL defaults stay honest.
ALTER TABLE grievances ADD COLUMN IF NOT EXISTS detail TEXT NOT NULL DEFAULT '';
ALTER TABLE grievances ADD COLUMN IF NOT EXISTS cp_typ TEXT NOT NULL DEFAULT '';
ALTER TABLE grievances ADD COLUMN IF NOT EXISTS target TEXT NOT NULL DEFAULT '';
