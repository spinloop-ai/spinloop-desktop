# Tasks

## 1. Nested menu lifecycle

- [x] 1.1 Track open top-level and submenu identities and install the controller delegate on Engines and Aliases; verify a regression test proves a submenu close does not release the parent menu guard and refreshes retain submenu instances
- [x] 1.2 Flush structural pending snapshots only after the last open menu closes; verify the close-time regression test

## 2. Live engine presentation

- [x] 2.1 Update existing engine text and chart items in place when only live values change; verify uptime, identity, CPU/memory/GPU, and other metrics refresh while menu, submenu, item, and view identities remain unchanged
- [x] 2.2 Add chart-row updating with tooltip and redraw invalidation, and update `macos/README.md`; verify the chart-view test and documented live behaviour
- [x] 2.3 Preserve deferred structural updates and nested-menu guarding; verify regressions cover row/engine/alias changes and a submenu closing before its parent
- [x] 2.4 Omit chart rows with no current value or non-nil history sample; verify empty, partially missing, and history-only presentation tests
- [x] 2.5 Verify the menu omits dead rows and defers row-availability changes while open, and update `macos/README.md`
- [x] 2.6 Emit only available supplementary text and remove chart-backed resource strings; verify unavailable values and named GPUs produce no duplicate text rows
- [x] 2.7 Update menu regressions and `macos/README.md` for the simplified supplementary presentation; verify available zero values remain visible
- [ ] 2.8 Remove the opaque chart background fill and update `macos/README.md`; verify an untouched rendered pixel is transparent and existing chart content tests still pass

## 3. Integration verification

- [ ] 3.1 Run the full Swift test suite and strict OpenSpec validation; verify all tests and validation pass

## Workflow follow-up

- Commit the revised plan and implementation separately, then update the existing draft pull request.
- Archive `keep-engine-submenu-open` after review so the main specification includes the live-update requirement; archiving is not performed by the draft-PR workflow.
