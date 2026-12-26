BEGIN;
CREATE TABLE app.vocabulary_practice_state (
  owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('mistake','session')),
  state_key text NOT NULL CHECK (state_key ~ '^[0-9a-f]{64}$'),
  payload jsonb NOT NULL CHECK (jsonb_typeof(payload)='object' AND octet_length(payload::text)<=65536),
  client_updated_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(owner_id,kind,state_key)
);
CREATE INDEX vocabulary_practice_state_recent
  ON app.vocabulary_practice_state(owner_id,kind,client_updated_at DESC,state_key);
ALTER TABLE app.vocabulary_practice_state ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_practice_state ON app.vocabulary_practice_state TO app_api
  USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid)
  WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_can_write());
GRANT SELECT,INSERT ON app.vocabulary_practice_state TO app_api;
GRANT UPDATE(payload,client_updated_at,updated_at) ON app.vocabulary_practice_state TO app_api;
REVOKE ALL ON app.vocabulary_practice_state FROM PUBLIC,anon,authenticated;
CREATE TABLE app.vocabulary_learning_preferences (
  owner_id uuid PRIMARY KEY REFERENCES app.profiles(id) ON DELETE CASCADE,
  daily_new_target smallint NOT NULL DEFAULT 10 CHECK (daily_new_target BETWEEN 5 AND 50)
);
ALTER TABLE app.vocabulary_learning_preferences ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_vocabulary_preferences ON app.vocabulary_learning_preferences TO app_api
  USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid)
  WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_can_write());
GRANT SELECT,INSERT ON app.vocabulary_learning_preferences TO app_api;
GRANT UPDATE(daily_new_target) ON app.vocabulary_learning_preferences TO app_api;
REVOKE ALL ON app.vocabulary_learning_preferences FROM PUBLIC,anon,authenticated;
COMMIT;
