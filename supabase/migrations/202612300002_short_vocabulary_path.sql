BEGIN;

CREATE OR REPLACE FUNCTION app_private.validate_vocabulary_path_release() RETURNS trigger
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
  IF total_count NOT BETWEEN 4 AND 15 OR max_position<>total_count OR
     valid_count<>total_count OR distinct_meanings<4 THEN
    RAISE EXCEPTION 'A vocabulary lesson requires 4–15 reviewed words and four distinct meanings'
      USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END $$;

COMMIT;
