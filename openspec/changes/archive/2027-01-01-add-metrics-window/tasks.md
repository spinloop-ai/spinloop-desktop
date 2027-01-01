# Tasks

## 1. Metrics window

- [x] 1.1 Add `MetricsWindowController` owning one reusable window titled `Metrics`, presenting the machine chart section, one section per running engine with its heading, Identity and Uptime rows, chart views, supplementary metric lines, and a **View Logs…** button, inside a scrollable content stack with the shared window layout helpers; verify window tests cover title, content, per-engine log buttons, and reuse
- [x] 1.2 Render the window from the same computed values as the submenu — machine chart rows and per-engine `EngineMenuSnapshot`s for running engines only — updating values in place and rebuilding a section only when its shape changes; verify tests cover in-place updates, shape changes, and the running-engine set following the daemon
- [x] 1.3 Show the no-data states — "Not connected to a daemon." when disconnected, "No running engines." when connected with only stopped or crashed engines — and restore the sections when data returns; verify tests cover both directions
- [x] 1.4 Apply the macOS HIG layout review: top/leading alignment, system typography and colors, wrapping metadata, header-aligned native buttons, and section separators; verify minimum, default, large, and repeated resize layouts keep row heights stable, preserve the requested window size, and scroll overflow

## 2. Menu integration

- [x] 2.1 Add an enabled top-level **Show Metrics** item as the first menu item, followed by a separator before daemon lifecycle and connection status items, present whether or not the daemon is connected, opening the window through `MenuBarController.showMetrics()`; remove the per-engine **Details…** items; verify menu tests cover placement in both connection states and the absence of details items
- [x] 2.2 Share the existing `WindowPresentation` so the window activates, centres, and comes forward like the other native windows, without changing `MenuBarController`'s convenience-init signature; verify the public-compatibility surface is unchanged and the reuse behaviour is tested

## 3. Live updates

- [x] 3.1 Push the latest metrics snapshot to the open window on every menu update, whatever the open-menu state is, including the disconnected state; verify tests cover value updates while open and the disconnect/reconnect cycle