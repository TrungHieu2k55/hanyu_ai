BEGIN;

-- Deletes one item for an admin. An item that was never published and that nothing
-- else uses is removed for good. Anything else leaves the learner's lists but keeps
-- its history, because saved words, attempts and scores still refer to it.
CREATE FUNCTION app_private.admin_delete_content(p_kind text, p_id text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
  root text;       -- table holding the item, or null for lessons
  revisions text;  -- table holding its versions
  owner_column text;
  released text;   -- true for a version that learners have seen
  found_item boolean;
  was_public boolean;
BEGIN
  IF NOT app_private.actor_is_admin() THEN
    RAISE EXCEPTION 'admin required' USING ERRCODE='42501';
  END IF;
  CASE p_kind
    WHEN 'vocabulary' THEN root := 'vocabulary'; revisions := 'vocabulary_revisions'; owner_column := 'entry_id';
    WHEN 'tests' THEN root := 'tests'; revisions := 'test_revisions'; owner_column := 'test_id';
    WHEN 'scenarios' THEN root := 'scenarios'; revisions := 'scenario_revisions'; owner_column := 'scenario_id';
    WHEN 'lessons' THEN revisions := 'vocabulary_path_lessons'; owner_column := 'id';
      released := 'published OR reviewed_at IS NOT NULL OR editorial_status=''withdrawn''';
    WHEN 'study-lessons' THEN revisions := 'study_lessons'; owner_column := 'id';
      released := 'published OR released_at IS NOT NULL OR editorial_status=''withdrawn''';
    ELSE RAISE EXCEPTION 'unknown kind' USING ERRCODE='22023';
  END CASE;
  released := coalesce(released, 'published_at IS NOT NULL OR status IN (''published'',''withdrawn'')');

  IF root IS NOT NULL THEN
    EXECUTE format('SELECT true FROM app.%I WHERE id::text=$1 FOR UPDATE', root) INTO found_item USING p_id;
  ELSE
    EXECUTE format('SELECT true FROM (SELECT 1 FROM app.%I WHERE id=$1 FOR UPDATE) x LIMIT 1', revisions)
      INTO found_item USING p_id;
  END IF;
  IF found_item IS NULL THEN RETURN NULL; END IF;

  IF p_kind='vocabulary' AND EXISTS (
    SELECT FROM app.vocabulary_path_words w
    JOIN app.vocabulary_path_lessons l ON l.id=w.lesson_id AND l.revision=w.revision AND l.published
    WHERE w.entry_id::text=p_id) THEN
    RETURN 'in_use';
  END IF;

  EXECUTE format('SELECT coalesce(bool_or(%s), false) FROM app.%I WHERE %I::text=$1',
    released, revisions, owner_column) INTO was_public USING p_id;
  IF NOT was_public THEN
    BEGIN
      IF p_kind='vocabulary' THEN
        UPDATE app.import_rows SET entry_id=NULL, revision_id=NULL WHERE entry_id::text=p_id;
      ELSIF p_kind='tests' THEN
        DELETE FROM app_private.answer_keys k USING app.questions q, app.test_revisions r
          WHERE k.question_id=q.id AND q.test_revision_id=r.id AND r.test_id::text=p_id;
        DELETE FROM app.questions q USING app.test_revisions r
          WHERE q.test_revision_id=r.id AND r.test_id::text=p_id;
      ELSIF p_kind='lessons' THEN
        DELETE FROM app.vocabulary_path_words WHERE lesson_id=p_id;
      END IF;
      EXECUTE format('DELETE FROM app.%I WHERE %I::text=$1', revisions, owner_column) USING p_id;
      IF root IS NOT NULL THEN
        EXECUTE format('DELETE FROM app.%I WHERE id::text=$1', root) USING p_id;
      END IF;
      RETURN 'deleted';
    EXCEPTION WHEN foreign_key_violation THEN
      NULL;  -- Something still uses it, so hide it below.
    END;
  END IF;

  IF root IS NOT NULL THEN
    EXECUTE format('UPDATE app.%I SET published_revision_id=NULL,
      archived_at=coalesce(archived_at, clock_timestamp()) WHERE id::text=$1', root) USING p_id;
    EXECUTE format('UPDATE app.%I SET status=''withdrawn'' WHERE %I::text=$1 AND status=''published''',
      revisions, owner_column) USING p_id;
  ELSE
    EXECUTE format('UPDATE app.%1$I l SET published=false, editorial_status=CASE
      WHEN revision=(SELECT max(revision) FROM app.%1$I x WHERE x.id=l.id) THEN ''archived'' ELSE ''withdrawn'' END
      WHERE id=$1 AND (published OR revision=(SELECT max(revision) FROM app.%1$I x WHERE x.id=l.id))', revisions)
      USING p_id;
  END IF;
  RETURN 'archived';
END $$;
REVOKE ALL ON FUNCTION app_private.admin_delete_content(text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_delete_content(text,text) TO app_api;

COMMIT;
