# Proposal

## Why

The menu needs a consistent grouping: metrics and engine/alias navigation at the top, app information in the middle, and daemon lifecycle and status rows immediately before Quit.

## What Changes

- Keep the optional running-engine count and **Show Metrics** at the top, followed by one separator.
- Place the connected **Engines** and **Aliases** submenus next, followed by one separator. When disconnected, omit them without leaving adjacent separators.
- Place **Settings…** and **About…** next, followed by one separator.
- Place **Start Spinloop** or **Stop Spinloop**, daemon lifecycle rows, and error/connection status rows next, with no separator between the lifecycle actions and status rows. Follow them with one separator and **Quit Spinloop Desktop**.
- Reuse a separator helper that skips insertion when the last item is already a separator, including in the engine and alias submenus.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: define the menu section order and prevent adjacent separators.

## Impact

Changes top-level menu construction and separator insertion in `MenuBarController`, plus exact menu-order tests. Menu actions, daemon requests, live metric updates, and shutdown confirmation behavior do not change.
