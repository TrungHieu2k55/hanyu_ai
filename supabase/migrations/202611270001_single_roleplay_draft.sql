BEGIN;

LOCK TABLE app.transcription_drafts IN SHARE ROW EXCLUSIVE MODE;

WITH ranked AS (
  SELECT draft.id, row_number() OVER (
    PARTITION BY draft.session_id
    ORDER BY EXISTS (
      SELECT 1 FROM app.ai_jobs job
      WHERE job.draft_id=draft.id AND job.session_id=draft.session_id
        AND ((job.status='queued' AND job.queue_deadline>clock_timestamp())
          OR (job.status='processing' AND job.processing_deadline>clock_timestamp()
              AND (job.execution_attempts<2 OR job.locked_until>clock_timestamp())))
    ) DESC, draft.created_at DESC, draft.id DESC
  ) AS position
  FROM app.transcription_drafts draft
  WHERE draft.status IN ('draft','confirmed')
)
UPDATE app.transcription_drafts draft SET status='discarded', version=version+1
FROM ranked WHERE ranked.id=draft.id AND ranked.position>1;

CREATE UNIQUE INDEX one_pending_roleplay_draft ON app.transcription_drafts(session_id)
  WHERE status IN ('draft','confirmed');

COMMIT;
