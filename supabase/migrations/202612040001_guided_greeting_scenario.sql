BEGIN;

ALTER TABLE app.scenarios
  DROP CONSTRAINT scenarios_id_check,
  ADD CONSTRAINT scenarios_id_check
    CHECK (id IN ('tourist', 'directions', 'taobao', 'business', 'greetings'));

INSERT INTO app.scenarios (id, title)
VALUES ('greetings', 'Chào hỏi và làm quen')
ON CONFLICT (id) DO NOTHING;

COMMIT;
