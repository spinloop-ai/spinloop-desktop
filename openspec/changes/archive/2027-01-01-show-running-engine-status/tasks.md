# Tasks

## 1. Menu status

- [x] 1.1 Replace **Daemon: running** with one disabled running-count item and green circle icon immediately above **Show Metrics** when engines are running; preserve the starting and stopping messages
- [x] 1.2 Treat status visibility changes as structural while menus are open; verify menu order, rendered icon colour, running/stopped/disconnected visibility, and deferred appearance in `MenuBarControllerTests`
- [x] 1.3 Title the item **1 engine running** or **N engines running** and update positive count changes in place; verify singular, plural, accessibility text, and menu-item identity

## 2. Verification

- [x] 2.1 Run the full macOS test suite, strict OpenSpec validation, and concord drift/overlap checks
- [ ] 2.2 Archive this change after review so `openspec/specs/macos-menu-bar-app/spec.md` is updated before merging
