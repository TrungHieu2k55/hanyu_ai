BEGIN;

-- Skill lessons can now be written by admins, up to HSK 6, with two new kinds:
-- a passage to read, and a sentence to listen to, each followed by a question.
DO $$
DECLARE item name;
BEGIN
  FOR item IN
    SELECT conname FROM pg_constraint
    WHERE conrelid='app.study_lessons'::regclass AND contype='c'
      AND (pg_get_constraintdef(oid) LIKE '%kind%' OR pg_get_constraintdef(oid) LIKE '%hsk_level%')
  LOOP
    EXECUTE format('ALTER TABLE app.study_lessons DROP CONSTRAINT %I', item);
  END LOOP;
END $$;
ALTER TABLE app.study_lessons ADD CONSTRAINT study_lessons_kind_check CHECK (kind IN
  ('pinyin','radical','grammar','reading','listening','sentence_order','pronunciation','dictation'));
ALTER TABLE app.study_lessons ADD CONSTRAINT study_lessons_hsk_level_check
  CHECK (hsk_level BETWEEN 1 AND 6);

ALTER TABLE app.study_lessons ADD COLUMN editorial_status text;
UPDATE app.study_lessons SET editorial_status =
  CASE WHEN published THEN 'published' WHEN released_at IS NOT NULL THEN 'withdrawn' ELSE 'draft' END;
ALTER TABLE app.study_lessons ALTER COLUMN editorial_status SET DEFAULT 'draft';
ALTER TABLE app.study_lessons ALTER COLUMN editorial_status SET NOT NULL;
ALTER TABLE app.study_lessons ADD CONSTRAINT study_lessons_editorial_status
  CHECK (editorial_status IN ('draft','in_review','published','withdrawn','archived')
    AND (published = (editorial_status = 'published')));

-- Seed scripts still set the published flag directly, as for vocabulary lessons.
CREATE TRIGGER sync_study_editorial_status BEFORE INSERT OR UPDATE
  ON app.study_lessons FOR EACH ROW EXECUTE FUNCTION app_private.sync_path_editorial_status();

CREATE POLICY admin_study_lessons_select ON app.study_lessons FOR SELECT TO app_api
  USING (app_private.actor_is_admin());
CREATE POLICY admin_study_lessons_insert ON app.study_lessons FOR INSERT TO app_api
  WITH CHECK (app_private.actor_is_admin() AND NOT published AND editorial_status='draft');
CREATE POLICY admin_study_lessons_update ON app.study_lessons FOR UPDATE TO app_api
  USING (app_private.actor_is_admin()) WITH CHECK (app_private.actor_is_admin());
GRANT INSERT ON app.study_lessons TO app_api;
GRANT UPDATE (editorial_status,published,released_at) ON app.study_lessons TO app_api;

COMMIT;
