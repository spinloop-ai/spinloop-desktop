# Spec Delta

## ADDED Requirements

### Requirement: Transient app-owned daemon startup failures are retried
The app SHALL retry transient daemon launch and readiness failures with exponential backoff, bounding all startup attempts and backoff delays to 30 seconds in total. Invalid configuration, duplicate starts, cancellation, and socket-path conflicts SHALL NOT be retried.

#### Scenario: Transient failure recovers
- **WHEN** an app-owned daemon launch or readiness attempt fails and a later attempt succeeds within the 30-second window
- **THEN** the app marks only the successful app-owned daemon as running and begins using its UDS endpoint

#### Scenario: Backoff is exponential and bounded
- **WHEN** a transient startup attempt fails while time remains in the retry window
- **THEN** the next attempt waits for an exponentially increasing delay and the combined attempt and delay time does not exceed 30 seconds

#### Scenario: Retry window is exhausted
- **WHEN** no startup attempt succeeds before the 30-second retry window expires
- **THEN** the app stops retrying, clears the failed app-owned attempt, returns to idle, and reports a sanitised startup failure

#### Scenario: Non-retryable conditions fail immediately
- **WHEN** the CLI is missing, the socket already exists before startup, another start is already active, or startup is cancelled
- **THEN** the app preserves the existing error or cancellation behaviour and makes no further launch attempt

#### Scenario: Failed attempts preserve process ownership
- **WHEN** an attempt that launched an app-owned child fails before readiness
- **THEN** the app terminates only that child and clears its ownership before any retry, without adopting or signalling an existing daemon

#### Scenario: A remaining socket path is not automatically healed
- **WHEN** a failed attempt leaves the configured socket path present
- **THEN** the app does not remove the path or launch a replacement and reports a sanitised startup failure
