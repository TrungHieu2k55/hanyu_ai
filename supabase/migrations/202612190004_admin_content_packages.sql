BEGIN;
CREATE TABLE app.admin_content_packages (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
  package_key text NOT NULL,
  version text NOT NULL,
  payload_hash text NOT NULL,
  payload jsonb NOT NULL,
  status text NOT NULL CHECK(status IN ('validated','invalid','completed')),
  report jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(owner_id,package_key,version)
);
CREATE UNIQUE INDEX admin_package_once ON app.admin_content_packages(package_key,version) WHERE status='completed';
ALTER TABLE app.admin_content_packages ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_admin_packages ON app.admin_content_packages TO app_api
 USING(owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_is_admin())
 WITH CHECK(owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_is_admin());
GRANT SELECT,INSERT ON app.admin_content_packages TO app_api;
GRANT UPDATE(payload_hash,payload,status,report) ON app.admin_content_packages TO app_api;
REVOKE ALL ON app.admin_content_packages FROM PUBLIC,anon,authenticated;
COMMIT;
