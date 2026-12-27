# Design

## Context

`MenuBarController.refresh()` assigns fresh daemon data and calls `rebuildMenu()` unconditionally after each successful poll. `rebuildMenu()` starts with `menu.removeAllItems()`, which replaces every item and submenu, including one currently being tracked by AppKit. Settings and Logs call `makeKeyAndOrderFront` directly; an `LSUIElement` accessory app can remain inactive, so ordering a window alone does not reliably give the user focus. The About controller on `feat/desktop-about-screen` uses the same window-ordering pattern, but that branch is not part of this change.

## Goals / Non-Goals

**Goals:**

- Preserve the existing five-second polling and daemon refresh requests while avoiding redundant AppKit menu destruction.
- Keep an open top-level menu or submenu usable when new metrics or other data arrive; apply the pending visual update after it closes.
- Make every native window opened from the menu activate the app and come forward and become key, including when reopening an existing window.
- Provide deterministic tests without requiring a particular window-server screen arrangement.

**Non-Goals:**

- No change to daemon polling intervals, request gating, connection resolution, credentials, or process ownership.
- No merge, rebase, or other modification of the separate About branch.
- No replacement of the existing native windows with panels, alerts, or a new UI framework.

## Decisions

### Snapshot-aware, non-destructive menu refresh

Derive an Equatable snapshot of the values that affect menu presentation: connection and lifecycle state, aliases, instances, metrics, stale/error messages, and the started-instance message. After a refresh, compare the new snapshot with the last rendered snapshot. If it is equal and no redraw is pending, leave the existing `NSMenu` and its items untouched. If it differs while a menu is closed, rebuild once. If a menu or submenu is open, record the pending snapshot and do not call `removeAllItems`; rebuild from the latest state when AppKit reports that the menu has closed. Explicit user actions may still request a refresh, but they must use the same non-destructive path rather than bypassing the open-menu guard.

Use AppKit menu visibility/delegate callbacks or a small injected menu-presentation adapter so tests can simulate an open menu and a close without relying on a physical screen. The initial menu construction remains immediate. A changed snapshot must eventually be rendered; skipping a redraw is only for an unchanged snapshot or a temporarily open menu.

### Shared foreground window presentation

Add a small AppKit window presenter used by Settings and Logs. Its production path calls `NSApp.activate(ignoringOtherApps: true)` before ordering the requested window front and making it key; ordering the application forward as well is acceptable where needed for accessory apps. Reuse the existing window controller and window instance rather than creating duplicates. Keep an injectable activation/order seam for tests so the required call order and reuse can be verified without depending on the test runner's active application. The About controller can adopt the same presenter when its separate branch is integrated; no About files are added or changed here.

## Risks / Trade-offs

- **[Open-menu tracking]** AppKit menu callbacks can be affected by other delegates → keep the tracking adapter isolated and preserve any existing delegate behaviour; test both top-level and submenu open states.
- **[Continuous metrics]** Metrics may change on every poll → an open menu defers the redraw rather than repeatedly closing, while a closed menu still updates promptly.
- **[Accessory activation]** Activation policy can affect focus → explicitly activate before ordering the window and test the call sequence through the injected seam.
- **[About integration]** About lives on another branch → define and test the shared presenter here, then apply it there without combining unrelated branch history.

## Migration Plan

No settings, credentials, daemon contracts, or persisted state are migrated. The next desktop build retains the existing polling behaviour but stops replacing an unchanged or open menu, and its native windows explicitly take focus. Rollback restores the previous AppKit controller and window controllers.
