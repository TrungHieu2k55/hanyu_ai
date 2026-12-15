BEGIN;

ALTER TABLE app.vocabulary_revisions
  DROP CONSTRAINT vocabulary_revisions_hsk_level_check,
  ADD CONSTRAINT vocabulary_revisions_hsk_level_check CHECK (hsk_level BETWEEN 1 AND 6);

COMMIT;
