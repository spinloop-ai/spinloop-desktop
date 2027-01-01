# Proposal

## Why

The **Engines** submenu is transient — it closes on the next click — and there is no way to keep the machine figures, or the running engines' state, identity, uptime, speed and prompt charts, and supplementary figures on screen while working elsewhere in the app, and no way to reach an engine's logs from those figures without returning to the menu.

## What Changes

- Add a top-level **Show Metrics** command as the first menu item, followed immediately by a separator before the daemon lifecycle and connection status items, enabled at all times; the window explains the no-data states itself.
- Add one reusable native window, owned by `MenuBarController`, titled **Metrics**, that shows the machine CPU, memory, and GPU charts followed by a section for every running engine: the heading `<instanceId> — running`, Identity and Uptime rows, that engine's speed and prompt charts, and its supplementary metric lines — all computed with the same rules as the submenu's sections. Stopped and crashed engines get no section.
- Keep the open window current: every menu update pushes the latest snapshot to the window in place, without moving focus or adding new accessibility announcements.
- When the daemon disconnects the window states that it is not connected; when no engine is running it states that; reconnection restores the sections.
- Give each running engine's section a **View Logs…** button that opens the same native logs window as the menu's **View Logs…** action for that engine.
- Follow macOS conventions from the Apple Human Interface Guidelines: a standard titled, closable, miniaturisable, resizable window; important content anchored at the top/leading edge; native rounded push buttons for the in-app log actions rather than link styling, which the HIG reserves for external destinations; system typography and semantic colors; wrapping labels; and one vertical scroll view for content that exceeds the window.

## Capabilities

### New Capabilities

- `metrics-window`: a native window showing the machine charts and every running engine's figures, updated in place from daemon polls, with no-data states and a path to each engine's logs.

### Modified Capabilities

- `macos-menu-bar-app`: a top-level **Show Metrics** command is added, and the native-window requirements (centring, activation, keyboard reachability) name the new window.

## Impact

Changes the Swift AppKit menu controller and adds one window controller in `macos/Sources/SpinloopDesktopApp`, with tests. `EngineMenuSnapshot` becomes internal so the window renders exactly the same computed values as the submenu. No daemon endpoint, contract, credential handling, or Settings change, and no change to `MenuBarController`'s public convenience-init signature. Menu stability rules are unchanged: the window is not a menu, so it updates on every poll regardless of open-menu state.