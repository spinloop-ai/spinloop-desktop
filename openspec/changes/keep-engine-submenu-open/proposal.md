# Proposal

## Why

The five-second daemon poll can replace AppKit menu items while the Engines submenu is open, causing the submenu to disappear and reload. The controller currently tracks only one open-menu Boolean and installs its delegate on the top-level menu, so nested submenu lifecycle callbacks are not handled reliably.

## What Changes

- Track top-level, Engines, and Aliases menu open/close callbacks independently.
- Preserve the existing five-second polling and snapshot-aware rendering: unchanged polls retain menu instances, and changed visuals are not destructively rebuilt while any menu remains open.
- Flush the latest pending presentation after the last open menu closes.
- Add regression coverage for an Engines submenu closing while its top-level menu remains open.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: clarify the stable-menu requirement for nested submenu lifecycle callbacks; the polling and deferred-redraw contract is otherwise unchanged.

## Impact

Changes `MenuBarController` menu delegate wiring and its AppKit tests. No daemon endpoint, request, authentication, polling-interval, or engine-lifecycle behaviour changes.
