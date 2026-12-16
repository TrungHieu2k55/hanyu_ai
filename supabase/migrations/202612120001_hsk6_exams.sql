BEGIN;

ALTER TABLE app.tests
  DROP CONSTRAINT tests_hsk_level_check,
  ADD CONSTRAINT tests_hsk_level_check CHECK (hsk_level BETWEEN 1 AND 6);

COMMIT;
