-- Removes the invented learners added by demo_learners.sql and nothing else.
BEGIN;

DO $remove$
DECLARE
  item text;
  demo constant text := 'dddddddd-0000-4000-8000-%';
BEGIN
  FOREACH item IN ARRAY ARRAY['activity_events','review_events','review_session_items','review_sessions',
    'review_schedules','learning_items','test_answers','test_attempts','operations','profiles'] LOOP
    EXECUTE format('DELETE FROM app.%I WHERE owner_id::text LIKE $1', item) USING demo;
  END LOOP;
  DELETE FROM auth.users WHERE id::text LIKE demo;
END
$remove$;

COMMIT;

SELECT count(*) AS nguoi_hoc_demo_con_lai FROM app.profiles WHERE id::text LIKE 'dddddddd-0000-4000-8000-%';
