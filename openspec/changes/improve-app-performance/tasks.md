# Tasks

## 1. Backend

- [x] 1.1 Install psycopg pool dependency and add bounded lifecycle-managed pools to API and AI workers, with direct connection fallback for single-use database instances. Verify full backend suite and timeout/error handling.
- [x] 1.2 Verify actor, role and rollback isolation using sequential and concurrent pooled transactions on dev Supabase without changing persistent data; benchmark warm pool versus direct connection.

## 2. Flutter

- [x] 2.1 Coalesce overlapping GET calls by URI and current token, isolate their response data, invalidate reuse on mutation, and test successes, errors and authorization changes.
- [x] 2.2 Verify online learner/admin/AI widget regression tests and static analysis for touched files.

## 3. Integration

- [x] 3.1 Restart dev backend and verify HTTP health with CNN and worker configuration; record measured performance and any unverified device timing.

## Verification

- Backend: 94 tests, 45 passed and 49 skipped (integration fixtures). Pool exhaustion, closure and queue limits return retryable errors.
- Dev Supabase: five direct and five warm-pool read transactions, median 461.1 ms and 157.0 ms respectively (65.9% lower); actor, role, rollback and receipt isolation passed, including concurrent transactions.
- Flutter: 118 passed, 1 skipped in online/practice suites; targeted static analysis clean.
- Dev API: restarted with OCR and roleplay workers; health returned database and CNN registry OK, worker configured. Existing account-deletion and cleanup configuration is missing, so overall health is degraded.
- Device startup and end-to-end provider latency have not been benchmarked in this change.
