# Proposal

## Why

The five-second daemon poll can replace AppKit menu items while the Engines submenu is open, causing the submenu to disappear and reload. Deferring every redraw avoids that reload but leaves visible uptime and resource statistics stale; nested menu callbacks also need independent tracking so a child close cannot release the parent’s guard.

## What Changes

- Track top-level, Engines, and Aliases menu open/close callbacks independently.
- Preserve the existing five-second polling and snapshot-aware rendering: unchanged polls retain menu instances.
- Update existing engine text and chart views in place when live values change while the menu is open, without replacing the menu, submenu, or their items.
- Defer structural and non-engine presentation changes until the last open menu closes, then render the latest pending snapshot.
- Add regression coverage for live metric updates, nested submenu closing, and deferred structural changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: require live in-place engine statistic updates during polling while preserving open menu identities and deferring structural changes.

## Impact

Changes `MenuBarController` menu delegate wiring and live presentation updates, `MetricChartView` redraw support, and their AppKit tests. No daemon endpoint, request, authentication, polling-interval, or engine-lifecycle behaviour changes.
