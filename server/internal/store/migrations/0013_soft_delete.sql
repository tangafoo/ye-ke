ALTER TABLE users
ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;

ALTER TABLE street_images
DROP CONSTRAINT IF EXISTS street_images_creator_user_id_fkey,
ADD CONSTRAINT street_images_creator_user_id_fkey FOREIGN KEY (creator_user_id) REFERENCES users (id) ON DELETE RESTRICT;