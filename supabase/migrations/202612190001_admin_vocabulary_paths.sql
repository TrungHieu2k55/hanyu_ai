BEGIN;

ALTER TABLE app.vocabulary_path_lessons ADD COLUMN editorial_status text;
ALTER TABLE app.vocabulary_path_lessons ADD COLUMN quiz_seed text;
UPDATE app.vocabulary_path_lessons SET editorial_status =
  CASE WHEN published THEN 'published' WHEN reviewed_at IS NOT NULL THEN 'withdrawn' ELSE 'draft' END;
ALTER TABLE app.vocabulary_path_lessons ALTER COLUMN editorial_status SET DEFAULT 'draft';
ALTER TABLE app.vocabulary_path_lessons ALTER COLUMN editorial_status SET NOT NULL;
ALTER TABLE app.vocabulary_path_lessons ADD CONSTRAINT path_editorial_status
  CHECK (editorial_status IN ('draft','in_review','published','withdrawn','archived')
    AND (published = (editorial_status = 'published')));

-- Existing seed and maintenance scripts update the published flag directly.
CREATE FUNCTION app_private.sync_path_editorial_status() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
  IF NEW.published THEN
    NEW.editorial_status := 'published';
  ELSIF TG_OP='UPDATE' AND OLD.published AND NEW.editorial_status='published' THEN
    NEW.editorial_status := 'withdrawn';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER sync_path_editorial_status BEFORE INSERT OR UPDATE
  ON app.vocabulary_path_lessons FOR EACH ROW EXECUTE FUNCTION app_private.sync_path_editorial_status();
REVOKE EXECUTE ON FUNCTION app_private.sync_path_editorial_status() FROM PUBLIC;

CREATE POLICY admin_path_lessons_select ON app.vocabulary_path_lessons FOR SELECT TO app_api
  USING (app_private.actor_is_admin());
CREATE POLICY admin_path_lessons_insert ON app.vocabulary_path_lessons FOR INSERT TO app_api
  WITH CHECK (app_private.actor_is_admin() AND NOT published AND editorial_status='draft');
CREATE POLICY admin_path_lessons_update ON app.vocabulary_path_lessons FOR UPDATE TO app_api
  USING (app_private.actor_is_admin()) WITH CHECK (app_private.actor_is_admin());
GRANT INSERT ON app.vocabulary_path_lessons TO app_api;
GRANT UPDATE (editorial_status,published,reviewed_at) ON app.vocabulary_path_lessons TO app_api;

CREATE POLICY admin_path_words_select ON app.vocabulary_path_words FOR SELECT TO app_api
  USING (app_private.actor_is_admin());
CREATE POLICY admin_path_words_insert ON app.vocabulary_path_words FOR INSERT TO app_api
  WITH CHECK (app_private.actor_is_admin() AND EXISTS (
    SELECT 1 FROM app.vocabulary_path_lessons l WHERE l.id=lesson_id
      AND l.revision=vocabulary_path_words.revision AND l.editorial_status='draft'));
GRANT INSERT ON app.vocabulary_path_words TO app_api;

CREATE TABLE app.path_admin_requests (
  owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
  request_key uuid NOT NULL,
  payload_hash text NOT NULL,
  response jsonb NOT NULL,
  PRIMARY KEY(owner_id,request_key)
);
ALTER TABLE app.path_admin_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY path_admin_own_requests ON app.path_admin_requests TO app_api
  USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_is_admin())
  WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_is_admin());
GRANT SELECT,INSERT ON app.path_admin_requests TO app_api;
REVOKE ALL ON app.path_admin_requests FROM PUBLIC,anon,authenticated;

COMMIT;
