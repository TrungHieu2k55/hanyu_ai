BEGIN;
CREATE TABLE app.vocabulary_coach_requests (
  owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
  client_key uuid NOT NULL,
  payload_hash text NOT NULL,
  status text NOT NULL CHECK (status IN ('processing','completed','failed')),
  response jsonb,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(owner_id,client_key),
  CHECK ((status='completed')=(response IS NOT NULL))
);
CREATE INDEX vocabulary_coach_daily ON app.vocabulary_coach_requests(owner_id,created_at);
ALTER TABLE app.vocabulary_coach_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_coach_requests ON app.vocabulary_coach_requests TO app_api
  USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid)
  WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_can_write());
GRANT SELECT,INSERT ON app.vocabulary_coach_requests TO app_api;
GRANT UPDATE(status,response,updated_at) ON app.vocabulary_coach_requests TO app_api;
REVOKE ALL ON app.vocabulary_coach_requests FROM PUBLIC,anon,authenticated;
COMMIT;
