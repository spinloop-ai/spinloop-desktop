# Design

## Context

`MenuBarController.start()` currently refreshes immediately, so an expected disconnected launch is rendered as an error. The process controller can launch and stop only a child it owns, while the connection resolver already distinguishes HTTP(S) endpoints from UDS. The menu is flat, and the Swift metrics model does not yet decode the retained history that the daemon and vendored contract already expose.

## Goals / Non-Goals

**Goals:**

- Establish a safe launch lifecycle for explicit HTTP(S), existing UDS, and absent UDS configurations.
- Keep all daemon-dependent work behind a successful authenticated connection and preserve app-owned process boundaries.
- Group connected controls into engine and alias submenus with a running count and inline current/history metrics.

**Non-Goals:**

- No new daemon endpoints, credential handling, or remote-daemon fallback to a local daemon.
- No adoption or termination of an existing or remote daemon, and no automatic deletion of a stale socket.
- No replacement of the existing log, Settings, alias-start, or stop confirmation flows.

## Decisions

### Connection lifecycle

Use the resolved endpoint as the lifecycle boundary. An explicit `.http` endpoint is external configuration: poll it without local process management and disable local Start/Stop actions. For the default `.unix` endpoint, launch only when the socket is absent; if a socket exists, connect read-only when responsive and otherwise leave it untouched. A successful owned start switches the client to that UDS endpoint before the first data refresh. Application shutdown cancels polling and calls the existing owned-child shutdown path only; it never signals an external daemon.

A small lifecycle state in `MenuBarController` will distinguish launching, connecting, connected, and disconnected states. Expected initial disconnected/starting states use neutral status text; later failures retain the existing sanitised error and stale-data behaviour. Refresh and action generation checks remain in place so cancelled work cannot update the menu.

### Menu structure

Build two `NSMenu` instances and attach them to top-level items. The engine item title is derived from `EngineState.isRunning`, and the alias item uses the existing daemon-returned order. Engine stop-all belongs to the engine submenu; alias reload belongs to the alias submenu. Disconnected state hides both submenus while leaving local lifecycle, Settings, and Quit available. Status, error, and started-instance messages remain top-level status items rather than daemon actions.

### Metrics and inline charts

Add Codable `HistorySample` and `HistoryGPU` models using the contract’s one-letter JSON keys and add `history` to `EngineMetrics`. A pure presentation layer will derive current gauge values and optional series from the same metrics snapshot. AppKit chart views will be attached to disabled, non-action menu items, with separate text/action items for logs and stopping; this preserves keyboard and accessibility behaviour without a new dependency. Missing samples remain gaps and missing current values remain unavailable. Stopped engines can show retained history without inventing current figures.

## Risks / Trade-offs

- **[Stale socket]** An existing socket may be stale and cannot be healed safely without deleting user state → leave it untouched and show an actionable connection/settings state.
- **[Remote unavailable]** A configured remote daemon may be offline → do not fall back to a local daemon; show the disconnected state and keep Settings available.
- **[Menu custom views]** AppKit menu views have different tracking and accessibility behaviour from ordinary items → use disabled chart-only items, separate action items, and native view/model tests.
- **[Older daemons]** History may be absent → retain current gauges/text and omit only the unavailable chart series.

## Migration Plan

Deploy the desktop app with a daemon that already exposes the existing metrics history contract. No API migration or persisted settings migration is required. Rollback is the previous desktop app bundle; the OpenSpec change is archived only after strict validation, Swift tests, contract tests, packaging, and documentation checks pass.
