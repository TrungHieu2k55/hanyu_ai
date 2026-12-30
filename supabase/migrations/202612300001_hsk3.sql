BEGIN;
CREATE TABLE app.hsk3_papers (
 id uuid PRIMARY KEY,
 title text NOT NULL CHECK (length(title) BETWEEN 1 AND 160),
 level smallint NOT NULL CHECK (level BETWEEN 1 AND 6),
 quick boolean NOT NULL,
 status text NOT NULL CHECK (status IN ('draft','published','withdrawn')),
 revision integer NOT NULL CHECK (revision>0),
 items jsonb NOT NULL CHECK (jsonb_typeof(items)='array' AND
 jsonb_array_length(items)=CASE WHEN quick THEN 20 ELSE (ARRAY[40,60,70,70,72,82])[level] END),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE app.hsk3_runs (
 owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
 ticket uuid NOT NULL,
 paper_id uuid NOT NULL REFERENCES app.hsk3_papers(id),
 started_at timestamptz NOT NULL DEFAULT now(),
 submitted_at timestamptz,
 answers jsonb,
 PRIMARY KEY(owner_id,ticket)
);
CREATE INDEX hsk3_run_paper ON app.hsk3_runs(owner_id,paper_id);
CREATE TABLE app.hsk3_progress (
 owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
 attempt_id text NOT NULL CHECK (length(attempt_id) BETWEEN 1 AND 96),
 state jsonb NOT NULL CHECK (jsonb_typeof(state)='object' AND octet_length(state::text)<=3145728),
 changed_ms bigint NOT NULL,
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(owner_id,attempt_id)
);
CREATE INDEX hsk3_recent ON app.hsk3_progress(owner_id,changed_ms DESC);
CREATE TABLE app.hsk3_requests (
 owner_id uuid NOT NULL REFERENCES app.profiles(id) ON DELETE CASCADE,
 request_id uuid NOT NULL,
 digest text NOT NULL,
 response jsonb NOT NULL,
 PRIMARY KEY(owner_id,request_id)
);
ALTER TABLE app.hsk3_papers ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.hsk3_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.hsk3_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE app.hsk3_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON app.hsk3_papers,app.hsk3_runs,app.hsk3_progress,app.hsk3_requests FROM PUBLIC,anon,authenticated,app_api;
GRANT SELECT,INSERT ON app.hsk3_papers,app.hsk3_runs,app.hsk3_progress,app.hsk3_requests TO app_api;
GRANT UPDATE(status,revision) ON app.hsk3_papers TO app_api;
GRANT UPDATE(answers,submitted_at) ON app.hsk3_runs TO app_api;
GRANT UPDATE(state,changed_ms,updated_at) ON app.hsk3_progress TO app_api;
CREATE POLICY hsk3_runs_owner ON app.hsk3_runs TO app_api
 USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid)
 WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_can_write());
CREATE POLICY hsk3_progress_owner ON app.hsk3_progress TO app_api
 USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid)
 WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_can_write());
CREATE POLICY hsk3_requests_owner ON app.hsk3_requests TO app_api
 USING (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid)
 WITH CHECK (owner_id=nullif(current_setting('app.actor_id',true),'')::uuid AND app_private.actor_can_write());
CREATE POLICY hsk3_read ON app.hsk3_papers FOR SELECT TO app_api
 USING (status='published' OR EXISTS (SELECT 1 FROM app.hsk3_runs r WHERE r.paper_id=hsk3_papers.id));
CREATE POLICY hsk3_admin ON app.hsk3_papers TO app_api
 USING (app_private.actor_is_admin()) WITH CHECK (app_private.actor_is_admin());
COMMIT;
