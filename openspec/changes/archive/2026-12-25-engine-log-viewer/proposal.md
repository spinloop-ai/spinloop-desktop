# Proposal

## Why

The daemon already retains bounded engine output for running, stopped, and crashed instances, but the desktop menu only exposes status and metrics. A crash therefore cannot be diagnosed from the app without leaving it or reading files directly.

## What Changes

- Add a **View Logs…** action for every identified engine instance, regardless of whether it is running, stopped, or crashed.
- Fetch the instance's bounded log through the existing authenticated daemon client and open a native macOS window containing the captured output, with clear missing-log and sanitised error states.
- Provide a manual refresh of the current log tail; do not add background log polling, direct file access, or a new daemon endpoint.

## Capabilities

### New Capabilities

- `engine-log-viewer`: native per-instance log viewing in the desktop app, including non-running instances and safe presentation of daemon responses.

### Modified Capabilities

None. The existing app changes remain pending archive; this change introduces the log-viewer behaviour as its own capability.

## Impact

The Swift daemon client and models, AppKit menu/window code, contract and UI tests, and macOS documentation are affected. The daemon API and its authentication model remain unchanged.
