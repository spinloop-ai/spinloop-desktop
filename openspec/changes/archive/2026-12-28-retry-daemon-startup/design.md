# Design

## Context

`DaemonProcessController.start` currently performs preflight validation, launches one child, and allows up to five seconds for readiness. Any launch or readiness error terminates that child and returns immediately. The controller already owns process cleanup, cancellation, and the `.starting`/`.running` state transitions, so the retry loop belongs there rather than in `MenuBarController`. See `proposal.md` and the `desktop-daemon` delta for the required behaviour.

## Goals / Non-Goals

**Goals:**

- Retry transient launch and readiness failures without changing menu or client code.
- Use one monotonic 30-second deadline for all launch/readiness attempts and backoff sleeps.
- Make backoff and deadline behaviour deterministic under test without real 30-second waits.
- Preserve child ownership, socket safety, sanitised errors, and cancellation.

**Non-Goals:**

- Retry remote daemon connections, engine operations, or post-start monitor failures.
- Remove stale socket files or adopt an existing daemon.
- Change stop confirmation, shutdown policy, connection settings, or public error messages.
- Add persistent retry state or automatic retries after the start call has finished.

## Decisions

### One controller-owned attempt loop

Keep CLI discovery and the initial idle/socket validation before the loop. Each iteration launches a new child and performs the existing readiness wait; only a successful child is retained and monitored. State remains `.starting` throughout the window, preventing concurrent starts. Extract attempt and failed-attempt cleanup helpers rather than recursively calling `start`, which would otherwise repeat preflight and complicate state ownership.

Alternatives considered: retrying in `MenuBarController` would duplicate lifecycle policy across callers, while recursively calling `start` would conflict with the existing `.starting` guard.

### Monotonic deadline and capped exponential backoff

Start with a 250 ms delay after the first transient failure, doubling after each subsequent failure. Cap each readiness wait and backoff sleep to the time remaining before the 30-second monotonic deadline; do not start another attempt after the deadline. Required cleanup of an already-launched failed child finishes before the start call returns so ownership is never abandoned.

Inject the monotonic time source and async sleep used by readiness/backoff timing, with production defaults and fake test implementations. This allows exact delay-sequence and deadline tests. A wall-clock `Date` deadline was rejected because system clock adjustments could shorten or extend the retry window.

### Narrow retry classification and socket refusal

Retry launcher errors and `.startupFailed` readiness/early-exit outcomes only while the deadline remains. Missing CLI, an already-active start, and cancellation remain immediate. Before every retry, check the configured socket path again: if a failed attempt or another process left it present, stop without deleting it or launching a replacement. Preserve `.socketAlreadyExists` for that conflict and sanitise exhausted transient failures as `.startupFailed`.

Alternatives considered: deleting a socket created during a failed attempt could delete another daemon's path in a race; ignoring the path could launch replacements contrary to the existing no-automatic-healing requirement.

### Per-attempt ownership cleanup

Track the current attempt's child separately from the loop. On failure, terminate and reap only that child, then clear `process`, `processIdentifier`, and `ownedProcessIdentifier` only if they still refer to it. Start the exit monitor only after readiness succeeds. Cancellation during readiness or backoff performs the same cleanup and throws `CancellationError` without another launch.

## Risks / Trade-offs

- [A failed daemon can leave its socket behind, preventing further retries] → Preserve the existing manual-intervention safety rule rather than deleting a path whose owner cannot be proven.
- [A 30-second startup keeps lifecycle controls in the starting state] → Keep the existing mutually exclusive state model and make every wait cancellation-aware.
- [Real-time retry tests would be slow and flaky] → Inject monotonic time and sleep, and test the delay sequence and deadline with a fake clock.
- [Cleanup of an unresponsive child can extend wall-clock time beyond the attempt/backoff deadline] → Retain the existing reap-before-return ownership guarantee; the 30-second bound governs attempts and backoff, not abandoning a live child.

## Migration Plan

No persisted state or data migration is required. Deploy the controller and spec change together. Roll back by reverting the controller change; any daemon successfully started before rollback remains subject to the existing app-owned stop and shutdown behaviour.
