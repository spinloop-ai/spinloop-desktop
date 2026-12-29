# Proposal

## Why

The native windows need premium macOS presentation rather than custom dashboard-like chrome. An adversarial HIG review also verified state and integration defects that can discard drafts, persist unapplied settings, block About, mix log responses across connections, and omit standard menu and keyboard behavior.

## What Changes

- Reorganise Settings into a visible, noncustomizable native toolbar with **Spinloop** and **Daemon Connection** panes, native selection, pane-specific titles, and app-session restoration of the last pane; remove the custom sidebar, selection drawing, and rounded cards.
- Preserve all four non-credential fields, placeholders, validation, sanitised errors, and global Save/Cancel actions. Preserve drafts when a visible window is re-presented, reset them after Cancel/close, and reveal and focus the offending field after validation failures.
- Apply valid connection settings before persisting them so a failed apply leaves previous preferences unchanged.
- Add a minimal native App/Edit/View/Window menu with About, Settings on Command–Comma, Quit, standard editing and window commands, and menu equivalents for toolbar destinations while retaining the status-item menu and `LSUIElement` behavior.
- Keep About available with an invalid daemon configuration, showing desktop metadata and the website while marking the daemon unavailable without network I/O; expose the website with native link accessibility.
- Preserve the upstream offset-based Follow Logs behavior and live in-place engine-menu updates while preventing late log responses from a previous daemon connection from changing the current Logs window; improve the native resizable layout and status accessibility.
- Give About a clearer application identity and metadata hierarchy, and centre Settings, About, and Logs through the shared native-window presentation path.
- Complete a full application accessibility pass covering the status item and icon alternatives, main and status menus, metric charts, Settings, About, and Logs, including accessible names, roles, values, relationships, focus order, keyboard paths, selected states, and sanitised announcements.
- Add behavioral AppKit and accessibility regression coverage, visual evidence, and macOS documentation while preserving daemon/version/link behavior, approved artwork, sanitised errors, and reusable windows. Document manual VoiceOver, Accessibility Inspector, and Full Keyboard Access checks separately from automated evidence.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: add native Settings toolbar/panes, application-menu, window-state, full-application accessibility, and About-availability requirements while retaining the upstream stable-polling, live-submenu, chart-row, and native-glass contracts.
- `desktop-daemon`: require Settings saves to apply valid connection values before persisting them and to leave previous preferences unchanged on failure.
- `engine-log-viewer`: require log responses to remain isolated to the daemon connection that initiated them while retaining manual refresh when Follow Logs is off and offset-based following when it is on.

## Impact

Affects the Swift AppKit Settings, About, and Logs controllers, application-menu setup, shared layout and window-presentation code, focused UI tests, three capability deltas, and macOS documentation. No daemon API, credential storage, connection-resolution, engine lifecycle, or centred-window contract is changing. Localization, icon-production changes, and menu-bar-extra product redesign are deferred. No breaking changes.
