BEGIN;

ALTER TABLE app.vocabulary_revisions
  ADD COLUMN source_snapshot boolean NOT NULL DEFAULT true;

DO $$
DECLARE
  source_constraint name;
BEGIN
  SELECT c.conname INTO STRICT source_constraint
  FROM pg_constraint c
  WHERE c.conrelid = 'app.vocabulary_revisions'::regclass
    AND c.contype = 'u'
    AND pg_get_constraintdef(c.oid) =
      'UNIQUE (entry_id, source_name, source_external_id, source_version)';

  EXECUTE format('ALTER TABLE app.vocabulary_revisions DROP CONSTRAINT %I', source_constraint);
END
$$;

CREATE UNIQUE INDEX vocabulary_revisions_source_snapshot_key
ON app.vocabulary_revisions (entry_id, source_name, source_external_id, source_version)
WHERE source_snapshot;

GRANT INSERT (source_snapshot) ON app.vocabulary_revisions TO app_api;

COMMIT;
