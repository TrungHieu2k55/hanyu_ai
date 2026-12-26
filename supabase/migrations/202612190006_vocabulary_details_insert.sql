-- Editorial revisions are append-only. Keep the existing RLS policies.
BEGIN;
GRANT INSERT (study_details) ON app.vocabulary_revisions TO app_api;
DO $verify$
BEGIN
  IF NOT has_column_privilege('app_api','app.vocabulary_revisions','study_details','INSERT') THEN
    RAISE EXCEPTION 'Column INSERT grant was not applied for app_api';
  END IF;
END;
$verify$;
COMMIT;
