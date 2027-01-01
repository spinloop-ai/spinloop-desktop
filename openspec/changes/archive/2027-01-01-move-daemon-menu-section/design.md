# Design

## Context

`MenuBarController.rebuildMenu()` builds the optional running-engine count and **Show Metrics**, then needs four distinct groups: connected engine/alias navigation, app information, daemon lifecycle and status rows, and Quit. Engine sections can also append a separator after every engine and then append another before **Stop All Engines…**, producing adjacent separators.

## Decisions

- Render the optional count and **Show Metrics**, then one separator and the connected **Engines** and **Aliases** submenus. Call the separator helper before **Settings…** and **About…**; when the engine/alias group is absent, the helper sees the existing Show Metrics separator and does not add another.
- Render **Settings…** and **About…**, then one separator and `addLifecycleAndStatusItems(to:snapshot:)`. That method keeps Start/Stop, lifecycle messages, stale/error/started-instance rows, and the disconnected row together without an internal separator. Add one final separator before Quit.
- Use `addSeparator(to:)` at every top-level, engine-submenu, and alias-submenu insertion point. It appends only when the menu has a last item and that item is not already a separator.
- Leave item targets, actions, snapshot equality, and live-update lookup unchanged. Engine and status items retain their existing titles or metadata, so polling behavior is unaffected by their position.

## Risks / Trade-offs

- Exact menu-order tests cover both the connected sequence and the disconnected sequence where the engine/alias group is absent.
- Separator suppression applies to submenus as well as the top-level menu, removing the duplicate before **Stop All Engines…** while preserving the intended single separator.
