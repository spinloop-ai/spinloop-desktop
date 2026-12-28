# Tasks

## 1. Nested menu lifecycle

- [x] 1.1 Track open top-level and submenu identities and install the controller delegate on Engines and Aliases; verify a regression test proves a submenu close does not release the parent menu guard and refreshes retain submenu instances
- [x] 1.2 Flush the latest pending snapshot only after the last open menu closes and update `macos/README.md`; verify the close-time regression test and the documented behaviour

## 2. Integration verification

- [x] 2.1 Run the full Swift test suite and strict OpenSpec validation; verify all tests and validation pass

## Workflow follow-up

- Commit the proposal before implementation and the implementation after verification, excluding any local plan file.
- Archive `keep-engine-submenu-open` after review so the main specification includes the nested-menu requirement; archiving is not performed by the draft-PR workflow.
