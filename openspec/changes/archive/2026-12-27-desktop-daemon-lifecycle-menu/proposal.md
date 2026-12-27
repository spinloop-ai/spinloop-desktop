# Proposal

## Why

The menu-bar app currently reports a daemon connection failure during its first launch before the user can start a daemon, and its flat menu exposes too many daemon-dependent commands at once. The launch lifecycle also needs to distinguish an explicitly configured daemon from a local app-owned daemon so remote settings remain authoritative.

## What Changes

- Make application launch own the daemon lifecycle deliberately: an explicitly configured HTTP(S) daemon URL is used as configured and never triggers local daemon launch or shutdown; with the default UDS configuration, connect to an existing daemon read-only, or launch an app-owned daemon only when no socket exists. Do not render an expected initial disconnected failure or issue daemon-dependent operations before a successful connection.
- Preserve app-owned process safety: application shutdown stops only a child launched by the app, never an existing or remote daemon, and does not substitute an engine stop-all request.
- Group connected daemon controls into **Engines (N running)** and **Aliases** submenus. Move **Stop All Engines…** into the engine submenu and **Reload Aliases** into the alias submenu; retain disconnected and connection-recovery behaviour.
- Add inline engine metrics presentation using current gauges and retained-history sparklines for the available dashboard metrics, including CPU, memory, GPU, generation speed, and prompt progress. Missing figures remain unavailable rather than becoming zero.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `desktop-daemon`: application launch, explicit URL precedence, existing-daemon connection, and app-owned shutdown behaviour.
- `macos-menu-bar-app`: connected menu grouping, running-engine counts, command placement, and inline gauge/sparkline presentation.

## Impact

Changes the desktop AppKit controller and process lifecycle, Swift metrics models and menu presentation, native menu/chart views, and their tests. The existing daemon metrics endpoint already supplies retained history; no new daemon API or credential behaviour is required. User-facing macOS documentation and the vendored contract tests will be checked for consistency.
