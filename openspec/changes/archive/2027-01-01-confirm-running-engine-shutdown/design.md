# Design

## Context

Both the status-menu Quit item and the native application-menu Quit item target `MenuBarController.quit()`. That method currently calls `NSApplication.terminate()` directly. `AppDelegate.applicationShouldTerminate()` owns the existing shutdown path, which stops polling and terminates only an app-owned daemon child. `MenuBarController.runningEngineCount` already restricts the count to current instances from a connected daemon.

## Decisions

- Keep the confirmation in `MenuBarController.quit()` so both user-facing Quit menu items and Command–Q share it. When `runningEngineCount` is greater than zero, present a warning alert with **Cancel** and **Quit Spinloop Desktop** buttons and a singular or plural running-count message. Cancel returns before termination; zero running engines bypasses this additional alert.
- Leave `AppDelegate.applicationShouldTerminate()` responsible for confirmed shutdown. This preserves polling cleanup, app-owned child termination, and the prohibition on signaling existing or remote daemons or issuing an engine stop-all request.
- Use internal `runAlert` and `terminateApplication` closures with production defaults of `NSAlert.runModal()` and `NSApplication.terminate()`. Tests replace them with recorders, so cancel and confirm behavior is covered without modal UI or actual termination. Public initialiser signatures remain unchanged.
- Route the existing **Stop Spinloop** alert through the same internal alert runner and retain its current confirmation requirement and message.

## Risks / Trade-offs

- Programmatic termination that does not pass through `MenuBarController.quit()` retains the existing behavior. Both explicit Quit menu items are verified to target `quit()`.
- The alert reports the count when it is presented. Confirmed termination still uses the latest process and connection state in the existing shutdown path.
