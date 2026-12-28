# Tasks

## 1. Bounded startup attempts

- [ ] 1.1 Add injectable monotonic timing and retry configuration with production defaults of 30 seconds overall and 250 ms initial backoff; verify existing controller call sites compile and current startup tests pass with short test timing.
- [ ] 1.2 Refactor startup into a deadline-bounded attempt loop with capped exponential backoff and per-attempt child cleanup; verify launch-failure and readiness-failure recovery tests show a later attempt succeeding and only the successful child being retained and monitored.
- [ ] 1.3 Preserve immediate missing-CLI, duplicate-start, pre-existing-socket, and cancellation behaviour, and recheck the socket before every retry; verify tests prove no further launch occurs and a remaining socket path is neither removed nor replaced.

## 2. Retry coverage and documentation

- [ ] 2.1 Add fake-clock and fake-sleep coverage for the exact doubling delay sequence, final delay capped at the deadline, exhaustion returning `.startupFailed`, and cancellation during backoff; verify `DaemonProcessControllerTests` passes without real 30-second waits.
- [ ] 2.2 Extend process/launcher fakes and regression tests for early process exit, readiness timeout, failed-child termination, ownership cleanup, and non-retryable validation failures; verify the complete `SpinloopDesktopCoreTests` suite passes.
- [ ] 2.3 Update `macos/README.md` to describe automatic exponential-backoff startup retries, the 30-second bound, and manual intervention for a remaining socket; verify the guide matches the `desktop-daemon` delta.

## 3. Integration verification

- [ ] 3.1 Run the full Swift build and test suites plus strict OpenSpec validation; verify all commands pass and review the final diff for unchanged remote-daemon and stop/shutdown behaviour.

## Workflow follow-up

- Commit the proposal artifacts separately from the implementation, then commit the implementation and coverage changes.
- Create a draft pull request and check CI; fix and push any test failures.
- Archive this change before merging so `openspec/specs/desktop-daemon/spec.md` includes the new requirement, then verify the archived result and squash-merge the green pull request.
