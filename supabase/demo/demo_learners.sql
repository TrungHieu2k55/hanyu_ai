-- DEMO DATA, NOT REAL LEARNERS.
-- Adds 24 invented learners so the admin page "Hiệu quả học tập" has figures to
-- show. They are named "Học viên Demo NN", have no password and cannot sign in.
-- Running it again replaces them with dates counted from today.
-- Undo with demo_learners_remove.sql. Do not put this file in migrations.
BEGIN;

DO $remove$
DECLARE
  item text;
  demo constant text := 'dddddddd-0000-4000-8000-%';
BEGIN
  FOREACH item IN ARRAY ARRAY['activity_events','review_events','review_session_items','review_sessions',
    'review_schedules','learning_items','test_answers','test_attempts','operations','profiles'] LOOP
    EXECUTE format('DELETE FROM app.%I WHERE owner_id::text LIKE $1', item) USING demo;
  END LOOP;
  DELETE FROM auth.users WHERE id::text LIKE demo;
END
$remove$;

DO $demo$
DECLARE
  joined_ago constant int[] := ARRAY[1,2,3,4,5,9,12,16,19,22,25,28,31,36,39,42,45,48,52,56,60,65,71,78];
  memory constant numeric[] := ARRAY[.67,.76,.85,.92,.92,.97];
  gaps constant int[] := ARRAY[1,3,6,15,30,60];
  words uuid[];
  exam record;
  quiz record;
  learner uuid;
  account jsonb;
  fields text;
  day_start timestamptz;
  at timestamptz;
  joined int;
  stops int;
  day int;
  slot int;
  nth int;
  score_l int;
  score_r int;
  quality int;
  picked int;
  skill numeric;
  session uuid;
  card record;
  shown uuid;
  op uuid;
  event uuid;
  attempt uuid;
  before jsonb;
  after jsonb;
  exam_days int[];
BEGIN
  PERFORM setseed(0.42);
  SELECT array_agg(id ORDER BY md5(hanzi || id::text)) INTO words FROM (
    SELECT v.id, v.hanzi FROM app.vocabulary v
    JOIN app.vocabulary_revisions r ON r.id = v.published_revision_id
    WHERE v.archived_at IS NULL AND r.status = 'published'
    ORDER BY r.hsk_level NULLS LAST, md5(v.hanzi) LIMIT 40) AS w;
  IF coalesce(cardinality(words), 0) < 10 THEN
    RAISE EXCEPTION 'Cần ít nhất 10 từ vựng đã xuất bản trước khi thêm dữ liệu demo.';
  END IF;
  SELECT t.id AS test_id, t.published_revision_id AS revision_id INTO exam FROM app.tests t
  WHERE (SELECT count(*) FROM app.questions q JOIN app_private.answer_keys k ON k.question_id = q.id
         WHERE q.test_revision_id = t.published_revision_id) = 20
  ORDER BY t.hsk_level, t.id LIMIT 1;

  FOR person IN 1..cardinality(joined_ago) LOOP
    learner := ('dddddddd-0000-4000-8000-' || lpad(person::text, 12, '0'))::uuid;
    joined := joined_ago[person];
    day_start := (date_trunc('day', now() AT TIME ZONE 'Asia/Ho_Chi_Minh') - make_interval(days => joined))
      AT TIME ZONE 'Asia/Ho_Chi_Minh';
    -- Some learners give up, as in any app.
    stops := CASE WHEN joined > 7 AND person % 4 = 0 THEN 5 WHEN joined > 14 AND person % 5 = 3 THEN 13 ELSE 999 END;

    -- Supabase needs empty strings in the token columns. The test database only
    -- has some of these columns, so keep the ones that exist.
    account := jsonb_build_object('id', learner, 'instance_id', '00000000-0000-0000-0000-000000000000',
      'aud', 'authenticated', 'role', 'authenticated',
      'email', format('demo-%s@hanyu-demo.invalid', lpad(person::text, 2, '0')),
      'encrypted_password', '', 'email_confirmed_at', day_start, 'created_at', day_start, 'updated_at', day_start,
      'raw_app_meta_data', '{"provider":"email","providers":["email"]}'::jsonb,
      'raw_user_meta_data', '{"demo":true}'::jsonb,
      'confirmation_token', '', 'recovery_token', '', 'email_change_token_new', '', 'email_change', '',
      'email_change_token_current', '', 'phone_change', '', 'phone_change_token', '', 'reauthentication_token', '',
      'email_change_confirm_status', 0, 'is_sso_user', false, 'is_anonymous', false);
    SELECT string_agg(quote_ident(a.attname), ',') INTO fields FROM pg_attribute a
    WHERE a.attrelid = 'auth.users'::regclass AND a.attnum > 0 AND NOT a.attisdropped AND account ? a.attname::text;
    EXECUTE format('INSERT INTO auth.users (%s) SELECT %s FROM jsonb_populate_record(NULL::auth.users, $1)',
      fields, fields) USING account;
    INSERT INTO app.profiles(id, owner_id, display_name, hsk_target, created_at, updated_at)
    VALUES (learner, learner, 'Học viên Demo ' || lpad(person::text, 2, '0'), 1 + person % 3, day_start, day_start);

    FOR passed IN 0..joined LOOP
      day := joined - passed;
      CONTINUE WHEN passed > stops;
      CONTINUE WHEN passed > 0 AND random() > CASE WHEN joined <= 7 THEN .85
        WHEN extract(isodow FROM now() - make_interval(days => day)) >= 6 THEN .35 ELSE .58 END;
      -- Today's study must not lie in the future.
      at := least(day_start + make_interval(days => passed, hours => 19, mins => floor(random() * 150)::int),
        now() - interval '10 minutes');
      -- Up to three new words, then the words waiting longest.
      INSERT INTO app.learning_items(id, owner_id, entry_id, vocabulary_revision_id, created_at)
      SELECT gen_random_uuid(), learner, v.id, v.published_revision_id, at FROM app.vocabulary v
      WHERE v.id = ANY(words)
        AND NOT EXISTS (SELECT FROM app.learning_items i WHERE i.owner_id = learner AND i.entry_id = v.id)
      ORDER BY array_position(words, v.id) LIMIT 3;
      INSERT INTO app.review_schedules(owner_id, item_id, due_at, created_at)
      SELECT learner, i.id, at, at FROM app.learning_items i
      WHERE i.owner_id = learner AND NOT EXISTS (SELECT FROM app.review_schedules s WHERE s.item_id = i.id);

      session := gen_random_uuid();
      INSERT INTO app.review_sessions(id, owner_id, status, ended_at, created_at)
      VALUES (session, learner, 'completed', at + interval '6 minutes', at);
      slot := 0;
      FOR card IN
        SELECT i.id, i.entry_id, s.version, s.repetitions, s.interval_days, s.due_at, s.last_quality,
               v.hanzi, r.pinyin_display, r.vietnamese
        FROM app.learning_items i JOIN app.review_schedules s ON s.item_id = i.id
        JOIN app.vocabulary v ON v.id = i.entry_id
        JOIN app.vocabulary_revisions r ON r.id = i.vocabulary_revision_id
        WHERE i.owner_id = learner ORDER BY s.version = 1 DESC, s.due_at, array_position(words, i.entry_id) LIMIT 8
      LOOP
        slot := slot + 1;
        nth := card.version;
        -- Every fifth word is a hard one.
        quality := CASE WHEN random() < memory[least(nth, 6)]
            - CASE WHEN array_position(words, card.entry_id) % 5 = 1 THEN .3 ELSE 0 END
          THEN (ARRAY[3,4,4,5])[1 + floor(random() * 4)::int] ELSE 0 END;
        picked := CASE WHEN quality = 0 THEN 1 ELSE gaps[least(nth, 6)] END;
        before := jsonb_build_object('ease_factor', 2.5, 'interval_days', card.interval_days,
          'repetitions', card.repetitions, 'due_at', card.due_at, 'last_quality', card.last_quality,
          'version', card.version, 'algorithm_version', 'hanyu-sm2-v1');
        after := before || jsonb_build_object('interval_days', picked,
          'repetitions', CASE WHEN quality = 0 THEN 0 ELSE card.repetitions + 1 END,
          'due_at', at + make_interval(days => picked), 'last_quality', quality, 'version', card.version + 1);
        op := gen_random_uuid(); shown := gen_random_uuid(); event := gen_random_uuid();
        INSERT INTO app.operations(id, owner_id, operation, client_key, payload_hash, status, finished_at, created_at)
        VALUES (op, learner, 'review.rate', gen_random_uuid(), repeat('d', 64), 'completed', at, at);
        INSERT INTO app.review_session_items(id, owner_id, session_id, item_id, position, content_snapshot,
          schedule_version, revealed_at, state, created_at)
        VALUES (shown, learner, session, card.id, slot, jsonb_build_object('hanzi', card.hanzi,
          'pinyin', card.pinyin_display, 'vietnamese', card.vietnamese, 'note', NULL),
          card.version, at, 'reviewed', at);
        INSERT INTO app.review_events(id, owner_id, item_id, session_item_id, operation_id, quality,
          before_state, after_state, accepted_at, created_at)
        VALUES (event, learner, card.id, shown, op, quality, before, after, at + make_interval(secs => slot * 20), at);
        INSERT INTO app.activity_events(owner_id, review_event_id, occurred_at, created_at)
        VALUES (learner, event, at + make_interval(secs => slot * 20), at);
        UPDATE app.review_schedules SET interval_days = picked, last_quality = quality, version = version + 1,
          repetitions = (after->>'repetitions')::int, due_at = (after->>'due_at')::timestamptz
        WHERE item_id = card.id;
      END LOOP;
    END LOOP;

    CONTINUE WHEN exam.test_id IS NULL OR joined < 14;
    -- Days ago. Those who gave up only sat the first exam.
    exam_days := CASE WHEN stops < 999 THEN ARRAY[joined - 2]
      ELSE ARRAY[joined - 2, joined / 2, CASE WHEN person % 3 = 0 THEN 8 ELSE 1 + person % 5 END] END;
    skill := .42 + random() * .16;
    FOREACH day IN ARRAY exam_days LOOP
      at := day_start + make_interval(days => joined - day, hours => 20);
      op := gen_random_uuid(); attempt := gen_random_uuid(); score_l := 0; score_r := 0;
      INSERT INTO app.operations(id, owner_id, operation, client_key, payload_hash, status, finished_at, created_at)
      VALUES (op, learner, 'exam.start', gen_random_uuid(), repeat('d', 64), 'completed', at, at);
      INSERT INTO app.test_attempts(id, owner_id, operation_id, test_id, test_revision_id, status, started_at,
        deadline_at, submitted_at, score, listening_score, reading_score, created_at)
      VALUES (attempt, learner, op, exam.test_id, exam.revision_id, 'submitted', at,
        at + interval '20 minutes', at + interval '16 minutes', 0, 0, 0, at);
      FOR quiz IN
        SELECT q.id, q.position, q.kind, k.correct_index FROM app.questions q
        JOIN app_private.answer_keys k ON k.question_id = q.id
        WHERE q.test_revision_id = exam.revision_id ORDER BY q.position
      LOOP
        picked := quiz.correct_index;
        IF random() > (skill - CASE WHEN quiz.position % 6 = 2 THEN .25 ELSE 0 END) THEN
          picked := (quiz.correct_index + 1 + floor(random() * 3)::int) % 4;
        ELSIF quiz.kind = 'listening' THEN score_l := score_l + 5;
        ELSE score_r := score_r + 5;
        END IF;
        INSERT INTO app.test_answers(owner_id, attempt_id, test_revision_id, question_id, selected_index,
          answer_version, accepted_at, last_operation_id)
        VALUES (learner, attempt, exam.revision_id, quiz.id, picked, 1,
          at + make_interval(secs => quiz.position * 40), op);
      END LOOP;
      UPDATE app.test_attempts SET score = score_l + score_r, listening_score = score_l, reading_score = score_r
      WHERE id = attempt;
      INSERT INTO app.activity_events(owner_id, test_attempt_id, occurred_at, created_at)
      VALUES (learner, attempt, at + interval '16 minutes', at);
      skill := skill + .09;
    END LOOP;
  END LOOP;
END
$demo$;

COMMIT;

SELECT (SELECT count(*) FROM app.profiles WHERE id::text LIKE 'dddddddd-0000-4000-8000-%') AS nguoi_hoc_demo,
       (SELECT count(*) FROM app.review_events WHERE owner_id::text LIKE 'dddddddd-0000-4000-8000-%') AS luot_on_demo,
       (SELECT count(*) FROM app.test_attempts WHERE owner_id::text LIKE 'dddddddd-0000-4000-8000-%') AS bai_thi_demo;
