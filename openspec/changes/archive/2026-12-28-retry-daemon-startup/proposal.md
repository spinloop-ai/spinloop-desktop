# Proposal

## Why

A transient process-launch or readiness failure currently makes the app-owned daemon start fail immediately. Retrying transient startup failures gives the daemon a bounded opportunity to recover without requiring the user to repeat the action manually.

## What Changes

- Retry failed app-owned daemon launch/readiness attempts with exponentially increasing delays.
- Bound the complete startup retry window, including attempts and delays, to 30 seconds.
- Preserve immediate failure for invalid configuration, a pre-existing socket, repeated-start requests, and cancellation.
- Clean up each failed app-owned attempt before retrying and retain sanitised failure reporting when the window is exhausted.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `desktop-daemon`: Extend the app-owned daemon startup requirement with bounded exponential-backoff retry behaviour and its success, exhaustion, and cancellation scenarios.

## Impact

- `macos/Sources/SpinloopDesktopCore/DaemonProcessController.swift`
- `macos/Tests/SpinloopDesktopCoreTests/DaemonProcessControllerTests.swift` and related lifecycle integration coverage
- `openspec/specs/desktop-daemon/spec.md` after this change is archived
- No public API, dependency, or remote-daemon behaviour changes are intended.
