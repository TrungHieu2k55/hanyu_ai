-- Totals for the admin page "Hiệu quả học tập".
-- Row-level security keeps each learner's rows private, so this function reads
-- across accounts and returns only counts, never names, ids or learner notes.
BEGIN;

CREATE OR REPLACE FUNCTION app_private.learning_effectiveness(p_days integer)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $report$
DECLARE
  today date := (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date;
  first_day date;
  report jsonb;
BEGIN
  IF NOT EXISTS (
    SELECT FROM app.profiles
    WHERE id = nullif(current_setting('app.actor_id', true), '')::uuid AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Admin role required' USING ERRCODE = '42501';
  END IF;
  IF p_days IS NULL OR p_days NOT IN (7, 30, 90) THEN
    RAISE EXCEPTION 'Unsupported period' USING ERRCODE = '22023';
  END IF;
  first_day := today - p_days + 1;

  WITH learners AS MATERIALIZED (
    SELECT p.id, (p.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS joined
    FROM app.profiles p
    WHERE p.role = 'learner'
      AND NOT EXISTS (SELECT FROM app_private.account_deletions d WHERE d.owner_id = p.id)
  ), study_days AS MATERIALIZED (
    -- UNION keeps one row per learner and day.
    SELECT a.owner_id, a.local_day AS day
    FROM app.activity_events a JOIN learners l ON l.id = a.owner_id
    UNION
    SELECT s.owner_id, (s.created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
    FROM app.study_attempts s JOIN learners l ON l.id = s.owner_id
    UNION
    SELECT g.owner_id, (g.updated_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date
    FROM app.vocabulary_path_progress g JOIN learners l ON l.id = g.owner_id
  ), daily AS (
    SELECT d.day::date AS day, count(s.owner_id) AS active
    FROM generate_series(first_day::timestamp, today::timestamp, interval '1 day') AS d(day)
    LEFT JOIN study_days s ON s.day = d.day::date
    GROUP BY d.day
  ), returning_learners AS (
    -- Whole weeks only, so a learner is counted once their week has passed.
    SELECT count(*) FILTER (WHERE joined <= today - 14) AS week_eligible,
           count(*) FILTER (WHERE joined <= today - 14 AND EXISTS (
             SELECT FROM study_days s
             WHERE s.owner_id = l.id AND s.day BETWEEN l.joined + 7 AND l.joined + 13)) AS week_back,
           count(*) FILTER (WHERE joined <= today - 35) AS month_eligible,
           count(*) FILTER (WHERE joined <= today - 35 AND EXISTS (
             SELECT FROM study_days s
             WHERE s.owner_id = l.id AND s.day BETWEEN l.joined + 28 AND l.joined + 34)) AS month_back
    FROM learners l
  ), numbered_reviews AS MATERIALIZED (
    SELECT e.owner_id, e.item_id, e.quality >= 3 AS remembered,
           (e.accepted_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS day,
           row_number() OVER (PARTITION BY e.owner_id, e.item_id ORDER BY e.accepted_at, e.id) AS nth
    FROM app.review_events e JOIN learners l ON l.id = e.owner_id
  ), recall_periods AS (
    SELECT count(*) FILTER (WHERE day >= first_day) AS reviews,
           count(*) FILTER (WHERE day >= first_day AND remembered) AS remembered,
           count(DISTINCT owner_id) FILTER (WHERE day >= first_day) AS learners,
           count(*) FILTER (WHERE day < first_day) AS previous_reviews,
           count(*) FILTER (WHERE day < first_day AND remembered) AS previous_remembered,
           count(DISTINCT owner_id) FILTER (WHERE day < first_day) AS previous_learners
    FROM numbered_reviews WHERE day BETWEEN first_day - p_days AND today
  ), recall_steps AS (
    SELECT step.position, step.label, count(n.owner_id) AS reviews,
           count(n.owner_id) FILTER (WHERE n.remembered) AS remembered,
           count(DISTINCT n.owner_id) AS learners
    FROM (VALUES (1, '1', 1, 1), (2, '2', 2, 2), (3, '3', 3, 3), (4, '4-5', 4, 5), (5, '6+', 6, NULL))
      AS step(position, label, low, high)
    LEFT JOIN numbered_reviews n ON n.day BETWEEN first_day AND today
      AND n.nth >= step.low AND (step.high IS NULL OR n.nth <= step.high)
    GROUP BY step.position, step.label
  ), finished_exams AS MATERIALIZED (
    -- An exam that ran out of time without any answer says nothing about learning.
    SELECT a.id, a.owner_id, a.score, a.submitted_at, t.hsk_level,
           (a.submitted_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS day
    FROM app.test_attempts a JOIN learners l ON l.id = a.owner_id
    JOIN app.tests t ON t.id = a.test_id
    WHERE a.status IN ('submitted', 'timed_out')
      AND EXISTS (SELECT FROM app.test_answers x WHERE x.attempt_id = a.id AND x.selected_index IS NOT NULL)
  ), latest_exam AS (
    SELECT DISTINCT ON (owner_id) * FROM finished_exams
    WHERE day BETWEEN first_day AND today ORDER BY owner_id, submitted_at DESC, id DESC
  ), exam_pairs AS (
    -- Same learner and same HSK level, so scores can be compared.
    SELECT f.score AS first_score, n.score AS latest_score
    FROM latest_exam n CROSS JOIN LATERAL (
      SELECT x.id, x.score FROM finished_exams x
      WHERE x.owner_id = n.owner_id AND x.hsk_level = n.hsk_level
      ORDER BY x.submitted_at, x.id LIMIT 1
    ) f WHERE f.id <> n.id
  ), hard_words AS (
    -- Words from the shared dictionary only. Personal entries stay private.
    SELECT v.id AS entry_id, v.hanzi, r.pinyin_display AS pinyin, r.vietnamese,
           count(DISTINCT n.owner_id) AS learners, count(*) AS total,
           count(*) FILTER (WHERE NOT n.remembered) AS wrong
    FROM numbered_reviews n
    JOIN app.learning_items i ON i.id = n.item_id AND i.owner_id = n.owner_id
    JOIN app.vocabulary v ON v.id = i.entry_id AND v.archived_at IS NULL
    JOIN app.vocabulary_revisions r ON r.id = v.published_revision_id
    WHERE n.day BETWEEN first_day AND today
    GROUP BY v.id, v.hanzi, r.pinyin_display, r.vietnamese
    HAVING count(DISTINCT n.owner_id) >= 3 AND count(*) FILTER (WHERE NOT n.remembered) > 0
    ORDER BY count(*) FILTER (WHERE NOT n.remembered)::numeric / count(*) DESC, wrong DESC, v.id
    LIMIT 8
  ), hard_questions AS (
    SELECT q.id AS question_id, q.prompt, q.position, q.kind, t.title AS test_title, t.hsk_level,
           count(DISTINCT x.owner_id) AS learners, count(*) AS total,
           count(*) FILTER (WHERE x.selected_index <> k.correct_index) AS wrong
    FROM finished_exams f
    JOIN app.test_answers x ON x.attempt_id = f.id AND x.selected_index IS NOT NULL
    JOIN app.questions q ON q.id = x.question_id
    JOIN app_private.answer_keys k ON k.question_id = q.id
    JOIN app.test_revisions r ON r.id = q.test_revision_id
    JOIN app.tests t ON t.id = r.test_id
    WHERE f.day BETWEEN first_day AND today
    GROUP BY q.id, q.prompt, q.position, q.kind, t.title, t.hsk_level
    HAVING count(DISTINCT x.owner_id) >= 3
      AND count(*) FILTER (WHERE x.selected_index <> k.correct_index) > 0
    ORDER BY count(*) FILTER (WHERE x.selected_index <> k.correct_index)::numeric / count(*) DESC, wrong DESC, q.id
    LIMIT 8
  )
  SELECT jsonb_build_object(
    'from', first_day, 'to', today,
    'learners', jsonb_build_object(
      'total', (SELECT count(*) FROM learners),
      'new', (SELECT count(*) FROM learners WHERE joined BETWEEN first_day AND today),
      'active', (SELECT count(DISTINCT owner_id) FROM study_days WHERE day BETWEEN first_day AND today)),
    'daily', (SELECT jsonb_agg(jsonb_build_object('day', day, 'active', active) ORDER BY day) FROM daily),
    'returning', (SELECT to_jsonb(x) FROM returning_learners x),
    'recall', (SELECT to_jsonb(x) FROM recall_periods x),
    'recall_steps', (SELECT jsonb_agg(to_jsonb(x) - 'position' ORDER BY x.position) FROM recall_steps x),
    'exams', (SELECT jsonb_build_object(
      'takers', (SELECT count(*) FROM latest_exam), 'compared', count(*),
      'improved', count(*) FILTER (WHERE latest_score > first_score),
      'first_average', round(avg(first_score), 1),
      'latest_average', round(avg(latest_score), 1)) FROM exam_pairs),
    'words', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.wrong::numeric / x.total DESC, x.wrong DESC, x.entry_id)
      FROM hard_words x), '[]'::jsonb),
    'questions', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.wrong::numeric / x.total DESC, x.wrong DESC, x.question_id)
      FROM hard_questions x), '[]'::jsonb)
  ) INTO report;
  RETURN report;
END
$report$;

REVOKE ALL ON FUNCTION app_private.learning_effectiveness(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.learning_effectiveness(integer) TO app_api;

COMMIT;
