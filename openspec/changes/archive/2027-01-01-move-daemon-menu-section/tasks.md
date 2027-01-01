# Tasks

## 1. Menu layout

- [x] 1.1 Order the menu as optional count, **Show Metrics**, separator, connected **Engines** and **Aliases**, separator, **Settings…** and **About…**, separator, daemon lifecycle and status rows, separator, Quit
- [x] 1.2 Keep daemon lifecycle actions and status rows in one bottom section without an internal separator, and use conditional separator insertion to prevent duplicates when sections are absent
- [x] 1.3 Verify exact connected and disconnected ordering, daemon error-row placement, and the absence of adjacent separators in every menu

## 2. Verification

- [x] 2.1 Run the full macOS test suite, strict OpenSpec validation, and concord drift/overlap checks
- [ ] 2.2 Archive this change after review so `openspec/specs/macos-menu-bar-app/spec.md` is updated before merging
