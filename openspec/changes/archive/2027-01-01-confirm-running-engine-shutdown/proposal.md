# Proposal

## Why

**Stop Spinloop** already requires confirmation, but **Quit Spinloop Desktop** currently terminates immediately even when engines are running. This makes it easy to disrupt active work without an explicit choice.

## What Changes

- Preserve the existing **Stop Spinloop** confirmation.
- When a connected daemon reports at least one running engine, show a confirmation with the running count before quitting. Cancelling leaves the app and its polling running; confirming follows the existing shutdown path.
- Quit directly without this additional alert when no engines are running.
- Preserve process ownership: only an app-owned daemon child is terminated, existing and remote daemons are not signaled, and no engine stop-all request is issued.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `desktop-daemon`: add a running-engine confirmation before Quit while preserving the existing Stop Spinloop confirmation and shutdown ownership rules.

## Impact

Changes `MenuBarController` quit handling and its menu tests. Internal alert and termination injection points allow cancellation tests without displaying modal UI or terminating the test process. Public initialiser signatures and daemon APIs do not change.
