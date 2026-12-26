BEGIN;
ALTER TABLE app.vocabulary_revisions ADD COLUMN study_details jsonb NOT NULL DEFAULT '{}'::jsonb
  CHECK (jsonb_typeof(study_details)='object');
COMMIT;
