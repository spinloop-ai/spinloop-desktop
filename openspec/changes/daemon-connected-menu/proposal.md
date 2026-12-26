# Proposal

## Why

The menu currently reads aliases from the local machine's `config.json` and presents daemon-dependent actions even when no daemon is actively connected. This can show the wrong aliases and offer controls that cannot succeed.

## What Changes

- Replace local alias-registry loading with the daemon's `GET /v1/aliases` response; remove the local `config.json` alias parser and `AliasStore` while retaining configuration-directory resolution for Settings and daemon launch.
- Add a client for the daemon's `GET /v1/ping` endpoint and poll it periodically. Track connectivity from successful ping responses rather than from the configured endpoint alone, and retain the returned daemon version for compatibility checks.
- Hide the aliases section and **Stop All Engines…** while disconnected. Disable other daemon-dependent actions, including alias start, instance stop, log viewing, and alias reload, and show a sanitised disconnected state. Local daemon lifecycle controls, Settings, and Quit remain available according to their existing ownership rules.
- Update the vendored OpenAPI contract for ping and alias listing, with client, menu, contract, and documentation tests.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `daemon-alias-api`: alias listing is daemon-reported and uses the same safe, authenticated API boundary as metadata and start.
- `macos-menu-bar-app`: alias controls and other daemon-dependent menu items are gated by actual ping-verified connectivity; local alias parsing is removed.

## Impact

Affects the Swift daemon client and models, menu controller, removal of local alias parsing in `Discovery.swift`, the vendored OpenAPI contract, tests, and `macos/README.md`. No credentials or local alias registry data will be read or persisted.
