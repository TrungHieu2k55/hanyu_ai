BEGIN;

ALTER TABLE app.questions DROP CONSTRAINT questions_check;

CREATE OR REPLACE FUNCTION app_private.exam_package_ready(p_revision uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
  SELECT count(*) = 20
    AND count(*) FILTER (WHERE q.kind = 'listening' AND q.audio_media_id IS NOT NULL) = 10
    AND count(*) FILTER (WHERE q.kind = 'reading') = 10
  FROM app.questions q JOIN app_private.answer_keys k ON k.question_id = q.id
  JOIN app.test_revisions r ON r.id = q.test_revision_id AND r.status = 'published' AND r.package_kind = 'p0'
  WHERE q.test_revision_id = p_revision
    AND NOT EXISTS (
      SELECT FROM jsonb_array_elements_text(q.options) AS option(value)
      WHERE char_length(btrim(option.value)) NOT BETWEEN 1 AND 1000
    )
$$;

COMMIT;
