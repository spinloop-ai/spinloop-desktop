# Tasks

## 1. Daemon log client and contract

- [x] 1.1 Add the allow-listed log response model and `DaemonClient.logs(instanceId:)` using existing validation, escaping, authentication, URL preflight, and redirect refusal; verify client tests cover the bounded logs path, optional fields, missing responses, sanitised failures, and remote-HTTP rejection before transport
- [x] 1.2 Extend contract tests to cover the vendored instance logs route and `LogsResponse` schema; verify `swift test --filter ContractTests` passes

## 2. Native log window and menu integration

- [x] 2.1 Add the AppKit log-window controller with a read-only text view, manual **Refresh**, generation-safe requests, distinct missing-log presentation, and sanitised errors; verify UI tests cover stopped/crashed content, missing logs, failure redaction, and refresh without background polling
- [x] 2.2 Add **View Logs…** menu items for every identified running, stopped, or crashed instance and no item for a missing ID; verify menu tests cover all states and missing identity
- [x] 2.3 Update `macos/README.md` with the log-window action, manual refresh, and no-direct-file-access behaviour; verify the documentation names the new control and safety boundaries

## 3. Integration verification

- [x] 3.1 Run `make`, `make contract-test`, `make validate`, and the app packaging/bundle checks; verify the Swift build and tests pass, strict OpenSpec validation passes, and the packaged app retains `LSUIElement=true`

## Workflow follow-up

- Archive `engine-log-viewer` after implementation and review, creating the main `engine-log-viewer` spec without disturbing the separately pending app changes.
- Update desktop PR #1 after review and joint testing.
