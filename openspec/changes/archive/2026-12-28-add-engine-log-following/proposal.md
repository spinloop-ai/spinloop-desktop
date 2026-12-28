# Proposal

## Why

The log window currently shows a static snapshot unless the user repeatedly selects **Refresh**. Users diagnosing a running engine need to watch new output arrive without manually polling or leaving the app.

## What Changes

- Add a **Follow Logs** toggle to the native log window. When enabled, the window periodically requests appended output using the daemon's existing log offset cursor, appends it to the displayed log, and scrolls to the newest content.
- Disable **Refresh** while following is enabled; re-enable it when following stops. With following disabled, preserve the existing manual-refresh behaviour and do not poll.
- Stop following when the user toggles it off, selects another instance, or closes the window. Handle truncated or replaced logs by resetting to the daemon-provided cursor rather than appending invalid output.
- Preserve the existing bounded initial load, missing-log messaging, sanitised failures, authentication, and daemon security policy. No daemon API or contract change is needed.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `engine-log-viewer`: add opt-in incremental log following and define its interaction with manual refresh, log rotation, instance changes, and window lifecycle.

## Impact

- `macos/Sources/SpinloopDesktopApp/LogWindowController.swift`: follow toggle, polling lifecycle, incremental rendering, and refresh button state.
- `macos/Sources/SpinloopDesktopCore/DaemonClient.swift`: support the existing optional `offset` query parameter for incremental log requests.
- Swift unit tests for the daemon client and log window controller.
- `openspec/specs/engine-log-viewer/spec.md` through this change's delta and `macos/README.md` user documentation.
- No new dependencies, daemon endpoints, or breaking changes.
