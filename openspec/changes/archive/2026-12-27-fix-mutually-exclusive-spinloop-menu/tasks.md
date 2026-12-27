# Tasks

## 1. Lifecycle menu presentation

- [x] 1.1 Update `MenuBarController` snapshot and menu rebuilding to show Start only for idle UDS, Stop only for starting/running/stopping UDS, and preserve the explicit-HTTP disabled pair; verify with the lifecycle menu tests
- [x] 1.2 Update lifecycle and disconnected menu regression tests for mutually exclusive visibility, including stopping-state disabled Stop behavior; verify with `MenuBarControllerTests`

## 2. Verification

- [x] 2.1 Run the macOS test suite and `openspec validate "fix-mutually-exclusive-spinloop-menu" --strict`; verify all tests pass and the change validates

## Workflow follow-up

- Archive the change after review so `openspec/specs/desktop-daemon/spec.md` is updated before merging.
