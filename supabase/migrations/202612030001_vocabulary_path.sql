BEGIN;

CREATE TABLE app.vocabulary_path_lessons (
  id text NOT NULL CHECK (id ~ '^[a-z0-9][a-z0-9-]{0,63}$'),
  revision integer NOT NULL CHECK (revision > 0),
  hsk_level smallint NOT NULL CHECK (hsk_level BETWEEN 1 AND 6),
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 120),
  position integer NOT NULL CHECK (position > 0),
  reviewed_at timestamptz,
  published boolean NOT NULL DEFAULT false,
  CHECK (NOT published OR reviewed_at IS NOT NULL),
  PRIMARY KEY (id, revision)
);
CREATE UNIQUE INDEX vocabulary_path_current ON app.vocabulary_path_lessons (id) WHERE published;

CREATE TABLE app.vocabulary_path_words (
  lesson_id text NOT NULL,
  revision integer NOT NULL,
  position smallint NOT NULL CHECK (position BETWEEN 1 AND 15),
  entry_id uuid NOT NULL,
  vocabulary_revision_id uuid NOT NULL,
  PRIMARY KEY (lesson_id, revision, position),
  UNIQUE (lesson_id, revision, entry_id),
  FOREIGN KEY (lesson_id, revision) REFERENCES app.vocabulary_path_lessons (id, revision),
  FOREIGN KEY (vocabulary_revision_id, entry_id) REFERENCES app.vocabulary_revisions (id, entry_id)
);

CREATE TABLE app.vocabulary_path_progress (
  owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
  lesson_id text NOT NULL,
  revision integer NOT NULL,
  version integer NOT NULL CHECK (version > 0),
  draft jsonb,
  score smallint CHECK (score BETWEEN 0 AND 5),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (owner_id, lesson_id, revision),
  FOREIGN KEY (lesson_id, revision) REFERENCES app.vocabulary_path_lessons(id, revision)
);
CREATE INDEX vocabulary_path_resume ON app.vocabulary_path_progress (owner_id, updated_at DESC) WHERE draft IS NOT NULL;

CREATE TABLE app.vocabulary_path_requests (
  owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
  request_key uuid NOT NULL,
  payload_hash text NOT NULL,
  response jsonb NOT NULL,
  PRIMARY KEY (owner_id, request_key)
);

ALTER TABLE app.vocabulary_path_lessons ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.vocabulary_path_words ENABLE ROW LEVEL SECURITY;
CREATE POLICY released_path_lessons ON app.vocabulary_path_lessons FOR SELECT TO app_api USING (reviewed_at IS NOT NULL);
CREATE POLICY released_path_words ON app.vocabulary_path_words FOR SELECT TO app_api USING (
  EXISTS (SELECT 1 FROM app.vocabulary_path_lessons l WHERE l.id=lesson_id AND l.revision=vocabulary_path_words.revision AND l.published)
);
GRANT SELECT ON app.vocabulary_path_lessons, app.vocabulary_path_words TO app_api;

DO $$
DECLARE item text;
BEGIN
  FOREACH item IN ARRAY ARRAY['vocabulary_path_progress', 'vocabulary_path_requests'] LOOP
    EXECUTE format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY', item);
    EXECUTE format('CREATE POLICY own_rows ON app.%I TO app_api USING (owner_id = nullif(current_setting(''app.actor_id'', true), '''')::uuid) WITH CHECK (owner_id = nullif(current_setting(''app.actor_id'', true), '''')::uuid AND app_private.actor_can_write())', item);
    EXECUTE format('GRANT SELECT, INSERT ON app.%I TO app_api', item);
    EXECUTE format('REVOKE ALL ON app.%I FROM PUBLIC, anon, authenticated', item);
  END LOOP;
END $$;
GRANT UPDATE (version, draft, score, updated_at) ON app.vocabulary_path_progress TO app_api;
REVOKE ALL ON app.vocabulary_path_lessons, app.vocabulary_path_words FROM PUBLIC, anon, authenticated;

CREATE FUNCTION app_private.validate_vocabulary_path_release() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
DECLARE valid_count integer; total_count integer; max_position integer; distinct_meanings integer;
BEGIN
  IF NOT NEW.published THEN RETURN NEW; END IF;
  SELECT count(*), max(w.position) INTO total_count,max_position
  FROM app.vocabulary_path_words w WHERE w.lesson_id=NEW.id AND w.revision=NEW.revision;
  SELECT count(*),count(DISTINCT r.vietnamese) INTO valid_count,distinct_meanings
  FROM app.vocabulary_path_words w
  JOIN app.vocabulary v ON v.id=w.entry_id AND v.published_revision_id=w.vocabulary_revision_id
  JOIN app.vocabulary_revisions r ON r.id=w.vocabulary_revision_id AND r.status='published'
  WHERE w.lesson_id=NEW.id AND w.revision=NEW.revision AND r.hsk_level=NEW.hsk_level
    AND EXISTS (SELECT 1 FROM jsonb_array_elements(r.examples) ex
      WHERE length(btrim(ex->>'hanzi'))>0 AND length(btrim(ex->>'vietnamese'))>0);
  IF total_count NOT BETWEEN 10 AND 15 OR max_position<>total_count OR
     valid_count<>total_count OR distinct_meanings<5 THEN
    RAISE EXCEPTION 'A vocabulary lesson requires 10–15 reviewed words and five distinct meanings'
      USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER validate_vocabulary_path_release BEFORE INSERT OR UPDATE
  ON app.vocabulary_path_lessons FOR EACH ROW EXECUTE FUNCTION app_private.validate_vocabulary_path_release();
REVOKE EXECUTE ON FUNCTION app_private.validate_vocabulary_path_release() FROM PUBLIC;

COMMIT;
