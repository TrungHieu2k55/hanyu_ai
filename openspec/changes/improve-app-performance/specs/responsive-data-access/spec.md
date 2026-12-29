# Spec Delta

## Purpose

Improve the responsiveness of authenticated learning, AI and administration data flows while retaining authorization checks, mutation visibility and bounded server resource use.

## ADDED Requirements

### Requirement: Reusable database sessions preserve request isolation
The API and interactive workers SHALL reuse bounded database connections while applying the current transaction's role and actor context independently. A failed transaction SHALL release the connection without exposing another actor's context.

#### Scenario: Actor changes on a reused connection
- **WHEN** consecutive transactions use different authenticated actors
- **THEN** each transaction sees only its own actor identity, role and permissions
- **AND** access checks remain in effect

#### Scenario: Temporary database exhaustion or error
- **WHEN** all bounded connections are busy or the database fails
- **THEN** the request receives the existing retryable database availability error within the checkout timeout
- **AND** failed writes are rolled back and connections remain available to later requests

### Requirement: Concurrent identical learner reads use a single request
The Flutter client SHALL merge identical overlapping authenticated GET operations and preserve independent response data for each consumer. Completed responses SHALL not replace a later fresh request.

#### Scenario: Two screens request the same queue concurrently
- **WHEN** both screens issue the same GET with the same token and query before the first completes
- **THEN** one network request serves both consumers and each receives the same result independently

#### Scenario: Mutation or account change interrupts read reuse
- **WHEN** a write starts or completes, or the access token changes
- **THEN** a later GET SHALL fetch a fresh network response instead of joining the earlier in-flight request

#### Scenario: Failed read
- **WHEN** a shared GET fails or times out
- **THEN** all waiting consumers receive the error and a later retry creates a new network request
