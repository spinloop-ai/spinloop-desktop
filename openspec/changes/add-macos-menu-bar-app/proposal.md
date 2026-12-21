# Proposal

## Why

Spinloop currently requires terminal commands to inspect and control local engines, and a GUI or launchd-launched process cannot reliably discover the CLI or its machine-local configuration through the user's shell environment. A native menu-bar app would provide at-a-glance engine status and alias-based controls without requiring a shell profile or changing the daemon implementation.

## What Changes

- Add a separate Swift macOS menu-bar app under `macos/`, packaged as a `.app` bundle with `LSUIElement` and a Spinloop template icon designed for macOS menu-bar use.
- Poll the daemon's multi-engine status and metrics endpoints using the daemon OpenAPI specification vendored at `macos/Contracts/openapi.yaml` as the app's contract source. The app targets instance routes and explicit `instanceId`/`all:true` stop semantics; it does not provide a cutover or compatibility layer for the retired singular daemon API.
- Present running-engine state and available statistics without treating missing values as zero, and mark failed or outdated data stale rather than current.
- Build engine controls from the machine-local registered Spinloop aliases, with explicit CLI and configuration discovery for GUI and launchd processes.
- Enable safe start and stop controls now. Alias start validates the machine-local alias with the discovered CLI, derives the required deploy config with Spinloop-compatible environment, preset, credential, and runner-dialect semantics, and sends it to `POST /v1/start` on the configured daemon URL; the returned `instanceId` and all failures are surfaced. Unsupported credentials fail closed rather than being discarded. Instance stop sends a non-empty `instanceId`; stop-all sends `all:true` only after explicit user confirmation. Empty or ambiguous stop requests send nothing, and stop-all is never the default.
- Discover the CLI through explicit settings, known locations, or a validated `PATH` fallback, and package tagged releases with a reproducible archive of the `.app` bundle.

## Capabilities

### New Capabilities

- `macos-menu-bar-app`: native app packaging, menu-bar presentation, daemon status and metrics display, alias-based controls, machine-local discovery, and safe engine starting and stopping.

### Modified Capabilities

- The vendored daemon contract snapshot is updated to the settled multi-engine API for this app. The daemon implementation and its API are not changed by this desktop change.

## Impact

Adds a Swift Package and macOS application sources, assets, tests, and user documentation under `macos/`, with a quickstart linked from the repository README. CI builds and tests from `macos/`, parses the vendored contract with a pinned Yams dependency, and verifies a reproducible release archive. The app consumes Spinloop's machine-local configuration read-only and uses the discovered CLI directly rather than sourcing a shell profile. Full multi-instance control uses the vendored multi-engine contract; no old singular API fallback is implemented.
