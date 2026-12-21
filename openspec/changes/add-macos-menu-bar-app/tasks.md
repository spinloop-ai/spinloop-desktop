# Tasks

## 1. Swift package and bundle

- [x] 1.1 Create `macos/Package.swift` with separate application and test targets; verify `swift package describe` succeeds from `macos/` and lists both targets.
- [x] 1.2 Add the AppKit application entry point and reproducible `.app` bundle packaging with `LSUIElement=true`; verify the built bundle's `Info.plist` with `plutil` and a bundle inspection test.
- [x] 1.3 Add the Spinloop menu-bar template icon and accessible name; verify an asset test checks template rendering and a light/dark menu-bar smoke check shows a legible icon.

## 2. Discovery and aliases

- [x] 2.1 Implement configuration-directory resolution and read-only alias loading matching `internal/config/config.go`; verify unit tests cover `SPINLOOP_CONFIG_DIR`, `XDG_CONFIG_HOME`, home fallback, explicit launchd overrides, malformed configuration, and stable alias ordering.
- [x] 2.2 Implement explicit CLI discovery and CLI-based alias selection without shell-profile sourcing; verify fake-CLI tests succeed with an empty inherited `PATH` and report an actionable error when no CLI exists.

## 3. Daemon contract and statistics

- [x] 3.1 Add an OpenAPI contract test that reads the vendored `macos/Contracts/openapi.yaml` and checks the client's instance routes and payload schemas; verify the test passes without an external main-repository path and fails when a fixture introduces drift.
- [x] 3.2 Implement the daemon status/metrics client and cancellable refresh lifecycle; verify mocked-transport tests cover running responses, omitted optional statistics, authentication/connection failures, stale data, and cancellation.
- [x] 3.3 Render engine state, identity, uptime, available statistics, and alias-based controls in the menu; verify UI tests show available values, mark missing values unavailable, and provide an empty-alias state.

## 4. Safe starting and stopping

- [x] 4.1 Implement alias start through explicit CLI discovery and the stop policy; verify unit tests prove missing, blank, or ambiguous requests send nothing, an instance ID is required for instance stop, and explicit `all:true` is sent only after confirmation.
- [x] 4.2 Add instance stop and confirmation states for stop-all controls; verify UI/fake-client tests show the controls enabled for the vendored multi-engine contract and record no request until the required identifier or explicit confirmation is supplied.

## 5. CI and integration validation

- [x] 5.1 Update the Swift CI job to enter `macos/`, run its build/tests, and use only the vendored OpenAPI contract; verify the workflow YAML and a CI-equivalent command succeed on macOS.
- [x] 5.2 Run the complete Swift build/test suite and a launchd-style smoke test with minimal environment; verify all tests pass, the `.app` bundle has `LSUIElement=true`, and discovery/status behavior works without shell `PATH` or configuration variables.
- [x] 5.3 Run the repository-pinned OpenSpec validation; verify `./node_modules/.bin/openspec validate --all --strict` from the repository root completes successfully.

## 6. Documentation

- [x] 6.1 Update the repository README and `macos/README.md` with build/install, template icon, status/metrics, aliases, explicit GUI/launchd discovery, and safe start/stop behaviour; remove superseded scaffolding/no-docs wording from the planning artifacts.
