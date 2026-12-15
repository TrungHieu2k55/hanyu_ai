BEGIN;

ALTER TABLE app.profiles
  DROP CONSTRAINT profiles_hsk_target_check,
  ADD CONSTRAINT profiles_hsk_target_check CHECK (hsk_target BETWEEN 1 AND 6);

COMMIT;
