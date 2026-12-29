# Proposal

## Why

Hanyu AI repeatedly creates remote PostgreSQL connections and identical reads can overlap in Flutter. This increases latency across the Home, review, vocabulary, progress, exams, AI jobs and Admin flows, especially on emulator and Web.

## What Changes

- Reuse bounded PostgreSQL connections for the FastAPI process and interactive OCR/role-play workers, with transaction-local authorization and rollback preserved.
- Coalesce identical concurrent Flutter GET operations within the same authenticated token and invalidate pending-read reuse when a mutation begins or finishes.
- Verify database role/actor isolation and retry behavior, benchmark existing and optimized read transactions, and run feature regression tests.

## Capabilities

### New Capabilities

- `responsive-data-access`: Reuse of remote connections and concurrent reads with bounded resource usage, current authorization, and fresh reads following mutations.

### Modified Capabilities

None. This is the first OpenSpec baseline for this repository.

## Impact

FastAPI lifecycle, PostgreSQL transaction infrastructure, OCR and role-play workers, Python dependencies, Flutter LearnerApi, online features and automated tests. No schema migration or API route change is required. Timing results will distinguish controlled benchmarks from app/device observations.
