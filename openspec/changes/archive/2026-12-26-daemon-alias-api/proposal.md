# Proposal

## Why

The desktop app currently duplicates Spinloop's alias parser and deployment derivation, invokes a CLI dry run, and sends engine credentials to `/v1/start`. The daemon now owns that work, so the app should use the daemon's safe alias API instead of maintaining a second grammar and credential policy.

## What Changes

- Replace CLI-based alias resolution and `POST /v1/start` with `GET /v1/aliases/{alias}` and `POST /v1/aliases/{alias}/start` on the configured daemon.
- Send only the alias name and an empty start object; the daemon resolves its own local Spinloop, environment, presets, and per-instance credentials.
- Keep daemon authentication and sanitised error handling, document the TLS requirement for remote daemon access, and warn explicitly when a remote URL uses `http://`.
- Remove the obsolete Swift resolver and its process-based tests while retaining the existing instance status, metrics, and explicit stop behaviour.

## Capabilities

### New Capabilities

- `daemon-alias-api`: direct desktop use of daemon-local alias metadata and instance-scoped alias start, without client-side Spinloop derivation or credential export.

### Modified Capabilities

None.

## Impact

Changes the Swift core client/models, alias starter, menu-bar start wiring, vendored OpenAPI contract, tests, and user documentation. The explicit `POST /v1/start` client and daemon API remain available for callers that already have a deploy config; the desktop alias path no longer uses it. No daemon implementation or daemon-local configuration format is changed by this desktop change.
