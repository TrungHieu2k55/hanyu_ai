BEGIN;

ALTER TABLE app.tests DROP CONSTRAINT tests_hsk_level_key;
CREATE INDEX tests_by_level ON app.tests (hsk_level, title, id);

ALTER TABLE app.scenarios DROP CONSTRAINT scenarios_id_check;
ALTER TABLE app.scenarios ADD CONSTRAINT scenarios_id_check
  CHECK (id ~ '^[a-z][a-z0-9-]{0,59}$');

CREATE POLICY admin_test_root_insert ON app.tests
  FOR INSERT TO app_api WITH CHECK (app_private.actor_is_admin());
CREATE POLICY admin_scenario_root_insert ON app.scenarios
  FOR INSERT TO app_api WITH CHECK (app_private.actor_is_admin());

GRANT INSERT (hsk_level, title) ON app.tests TO app_api;
GRANT INSERT (id, title) ON app.scenarios TO app_api;

ALTER TABLE app.operations DROP CONSTRAINT operations_operation_check,
  ADD CHECK (operation IN ('profile.bootstrap','consent.record','ocr.create','ocr.edit','job.cancel',
    'learning.save','learning.state','note.create','note.edit','note.delete','note.default',
    'review.start','review.state','review.reveal','review.rate','exam.start','exam.answer','exam.submit',
    'profile.update','personal.edit','personal.link','sample.resolve','ocr.delete','media.delete',
    'feedback.create','feedback.update','admin.word.create','admin.word.revise','admin.test.revise',
    'content.transition','admin.scenario.revise','writing.quiz','roleplay.start','roleplay.end',
    'roleplay.delete','roleplay.text_draft','roleplay.confirm','profile.avatar','admin.media',
    'import.start','import.map','import.validate','import.confirm','writing.predict','writing.confirm',
    'tts.content','roleplay.transcription','roleplay.turn','roleplay.audio','admin.test.create','admin.scenario.create','content.archive'));

ALTER TABLE app.vocabulary ADD COLUMN archived_at timestamptz;
ALTER TABLE app.tests ADD COLUMN archived_at timestamptz;
ALTER TABLE app.scenarios ADD COLUMN archived_at timestamptz;
ALTER TABLE app.scenario_revisions ADD COLUMN created_at timestamptz
  NOT NULL DEFAULT transaction_timestamp();
GRANT UPDATE (archived_at) ON app.vocabulary, app.tests, app.scenarios TO app_api;

COMMIT;
