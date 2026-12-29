# Design

## Context

See proposal.md. Existing Database.transaction opens a new TLS PostgreSQL connection per transaction; authenticated API traffic often performs a separate access transaction and operation transaction. Worker polling, heartbeat, OCR lexicon and audio jobs use the same infrastructure. Flutter uses a per-account LearnerApi with one HTTP client, but concurrent calls send separately.

## Goals / Non-Goals

- Reduce remote connect overhead and redundant simultaneous GETs without adding a persistent client cache.
- Preserve database roles, transaction-local actor/subject settings, Supavisor-compatible prepared statement behavior and error mapping.
- Preserve all routes, response contracts, schema, and review/test/AI state transitions. No production deployment in this change.

## Decisions

- Use psycopg_pool AsyncConnectionPool, with a min of 1 and max of 4 for the API, and max of 2 per interactive worker. Explicit lifecycle management, checkout timeout 5s, bounded waiting, idle eviction. Pool context commits/rolls back before returning connections. CLI/single-use Database instances retain direct connections. Retain separate authorization and operation checks rather than caching role/session state.
- Reuse identical overlapping GETs only within one LearnerApi, keyed by token and URI with mutation invalidation. Clone response maps/lists for each consumer so screen operations cannot change another result. Never cache completed responses or coalesce writes, uploads, deletion receipts or requests from different tokens.
- Measure actual read-only dev PostgreSQL transaction latency using identical SELECT settings with and without a warm pool. Run unit and widget regression checks for each lifecycle and feature path; report device measurements separately.

## Risks / Trade-offs

- A pooled connection can retain transaction state if misuse occurs. Use transaction-local settings and pool context cleanup; test alternating actor IDs and errors on one reused connection.
- More simultaneous connections can exhaust free-tier limits. Use small independent bounded pools and no startup dependency on immediate database availability.
- Coalesced reads could hide new results after a write. Clear tracking at write start/end, preserve original callers, use identity-based removal in completion handlers.

## Migration Plan

Install the pool dependency for dev/API builds and restart the dev backend after tests. Rollback by restoring the direct transaction path and Flutter get implementation; no database migration.
