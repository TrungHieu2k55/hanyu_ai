BEGIN;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('hanyu-learning-images-private', 'hanyu-learning-images-private', false, 5242880,
        ARRAY['image/webp']);
CREATE POLICY deny_learning_images_direct ON storage.objects AS RESTRICTIVE
  FOR ALL TO anon, authenticated
  USING (bucket_id <> 'hanyu-learning-images-private')
  WITH CHECK (bucket_id <> 'hanyu-learning-images-private');

CREATE TABLE app.learning_images (
  id uuid PRIMARY KEY,
  owner_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  operation_id uuid NOT NULL,
  fingerprint text NOT NULL,
  object_key text NOT NULL UNIQUE,
  mime_type text NOT NULL CHECK (mime_type = 'image/webp'),
  byte_size integer NOT NULL CHECK (byte_size BETWEEN 1 AND 5242880),
  width integer NOT NULL CHECK (width BETWEEN 1 AND 4096),
  height integer NOT NULL CHECK (height BETWEEN 1 AND 4096),
  state text NOT NULL DEFAULT 'staging' CHECK (state IN ('staging','ready','delete_pending','deleted')),
  expires_at timestamptz NOT NULL,
  UNIQUE (owner_id, operation_id)
);
ALTER TABLE app.learning_images ENABLE ROW LEVEL SECURITY;
CREATE POLICY api_read_learning_images ON app.learning_images FOR SELECT TO app_api
  USING (state = 'ready' OR app_private.actor_is_admin());
CREATE POLICY admin_insert_learning_images ON app.learning_images FOR INSERT TO app_api
  WITH CHECK (app_private.actor_is_admin() AND owner_id = nullif(current_setting('app.actor_id', true), '')::uuid);
CREATE POLICY admin_update_learning_images ON app.learning_images FOR UPDATE TO app_api
  USING (app_private.actor_is_admin()) WITH CHECK (app_private.actor_is_admin());
GRANT SELECT, INSERT ON app.learning_images TO app_api;
GRANT UPDATE (state, expires_at) ON app.learning_images TO app_api;
CREATE INDEX learning_image_cleanup ON app.learning_images (expires_at, id) WHERE state != 'deleted';

DO $migration$
DECLARE tab text;
BEGIN
  FOREACH tab IN ARRAY ARRAY['vocabulary_revisions','questions','scenario_revisions']
  LOOP
    EXECUTE format('ALTER TABLE app.%I ADD COLUMN illustration jsonb,
      ADD COLUMN illustration_id uuid GENERATED ALWAYS AS ((illustration->>''media_id'')::uuid) STORED REFERENCES app.learning_images(id),
      ADD CHECK (illustration IS NULL OR (jsonb_typeof(illustration) = ''object''
        AND illustration->>''media_id'' IS NOT NULL AND nullif(btrim(illustration->>''alt''), '''') IS NOT NULL
        AND nullif(btrim(illustration->>''source''), '''') IS NOT NULL))', tab);
    EXECUTE format('GRANT SELECT (illustration, illustration_id), INSERT (illustration) ON app.%I TO app_api', tab);
    EXECUTE format('CREATE INDEX ON app.%I (illustration_id) WHERE illustration_id IS NOT NULL', tab);
  END LOOP;
END
$migration$;
ALTER TABLE app.questions ADD COLUMN illustration_required boolean NOT NULL DEFAULT false;
GRANT SELECT (illustration_required), INSERT (illustration_required) ON app.questions TO app_api;

CREATE FUNCTION app_private.claim_learning_image_cleanup(batch_size integer)
RETURNS TABLE(id uuid, object_key text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $claim$
BEGIN
  RETURN QUERY WITH candidates AS (
    SELECT m.id FROM app.learning_images m
    WHERE m.expires_at <= clock_timestamp() AND m.state IN ('staging','ready','delete_pending')
      AND NOT EXISTS (SELECT FROM app.vocabulary_revisions r WHERE r.illustration_id = m.id)
      AND NOT EXISTS (SELECT FROM app.scenario_revisions r WHERE r.illustration_id = m.id)
      AND NOT EXISTS (SELECT FROM app.questions q WHERE q.illustration_id = m.id)
    ORDER BY m.expires_at, m.id LIMIT greatest(1, least(batch_size,100))
    FOR UPDATE OF m SKIP LOCKED
  )
  UPDATE app.learning_images m SET state='delete_pending', expires_at=clock_timestamp()+interval '5 minutes'
  FROM candidates c WHERE m.id=c.id
    AND NOT EXISTS (SELECT FROM app.vocabulary_revisions r WHERE r.illustration_id = m.id)
    AND NOT EXISTS (SELECT FROM app.scenario_revisions r WHERE r.illustration_id = m.id)
    AND NOT EXISTS (SELECT FROM app.questions q WHERE q.illustration_id = m.id)
  RETURNING m.id, m.object_key;
END;
$claim$;
CREATE FUNCTION app_private.finish_learning_image_cleanup(image_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $finish$
  UPDATE app.learning_images SET state='deleted' WHERE id=image_id AND state='delete_pending';
$finish$;
REVOKE ALL ON FUNCTION app_private.claim_learning_image_cleanup(integer),
  app_private.finish_learning_image_cleanup(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.claim_learning_image_cleanup(integer),
  app_private.finish_learning_image_cleanup(uuid) TO app_cleanup;

COMMIT;
