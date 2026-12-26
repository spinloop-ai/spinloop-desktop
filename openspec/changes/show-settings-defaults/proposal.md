# Proposal

## Why

The Settings window currently shows blank fields when a value is not explicitly configured, hiding the effective configuration and making first-run or launchd behaviour difficult to understand.

## What Changes

- Show resolved defaults as placeholder text for unset Settings fields, using the existing CLI discovery, configuration-directory, socket-path, and daemon-URL precedence.
- Keep placeholders separate from field values: saving an untouched field preserves its unset state and does not persist a default as an explicit override.
- Preserve explicit settings, environment overrides, UDS selection, authentication, and credential handling. If no CLI executable can be discovered, leave its placeholder empty; if no HTTP(S) URL is configured, show the UDS default rather than inventing a TCP URL.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `desktop-daemon`: the Settings window requirement now includes visible defaults for unset connection fields without changing the values saved or applied.

## Impact

Affects the native Settings window, connection/CLI discovery helpers, their tests, and macOS documentation. No daemon API, transport, or credential-storage changes are planned.
