# Proposal

## Why

The five-second daemon poll currently rebuilds the entire AppKit menu after every successful refresh, even when the visible state is unchanged. Replacing the menu items and submenus closes any submenu the user has open. Settings and Logs also order their windows forward without activating the menu-bar accessory application, so a window can appear behind another window or application and seem not to respond.

## What Changes

- Keep polling and daemon data behaviour unchanged, but make menu reconstruction snapshot-aware: an unchanged poll must retain the existing menu and submenu instances, and a refresh must not tear down an open menu or submenu. Defer a needed redraw until the menu closes.
- Add shared native-window presentation that activates the application and brings the requested window to the front and makes it key. Use it for Settings and Logs, and make the same presentation available to the separately maintained About window without merging that unrelated work.
- Add regression tests for unchanged polls, changed data with an open submenu, window activation/order, and reuse of an existing window; update the macOS documentation.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: stable menu refresh behaviour and foreground native-window presentation.

## Impact

Changes the AppKit menu controller, Settings and Logs window presentation, a shared window-presentation helper, related tests, and `macos/README.md`. The About implementation remains on its separate branch; this change defines the shared behaviour it should use when integrated. No daemon endpoint, credential, connection, or engine-lifecycle behaviour is changed.
