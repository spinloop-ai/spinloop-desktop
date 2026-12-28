# Tasks

## 1. Incremental daemon requests

- [x] 1.1 Add the source-compatible `logs(instanceId:offset:)` client overload and query-item request support, rejecting negative offsets before transport; verify the core target builds.
- [x] 1.2 Add daemon client tests for the escaped instance route, exact offset query, bearer authentication, and negative-offset rejection; verify the focused tests pass.

## 2. Follow Logs window behaviour

- [x] 2.1 Add the **Follow Logs** toggle and centralised button state, disable and guard **Refresh** while following, and extend the test fake to record offset requests; verify focused control-state tests pass.
- [x] 2.2 Implement sequential cursor-based polling, append/replace rendering, end scrolling, and stale-offset recovery with injectable interval and scroll action; verify tests cover appended content, successive cursors, scrolling, empty responses, and stale replacement.
- [x] 2.3 Cancel following on toggle-off, instance selection, and window close, and stop on missing logs or failures with safe messaging; verify tests cover cancellation, late responses, restored refresh state, and sanitised failures.
- [x] 2.4 Update `macos/README.md` with opt-in following, incremental append behaviour, and the **Refresh** interlock; verify the documentation matches the implemented controls and that no polling is documented while follow is off.
- [x] 2.5 Correct the follow checkbox and rendering so enabling scrolls immediately, the checked state is visible, incremental appends preserve existing text storage, and empty polls do not redraw; verify focused tests cover the checkbox style, actual visible rectangle, preserved attributes, and empty responses.
- [x] 2.6 Update the user documentation to describe the visible **Follow Logs** checkbox and immediate scroll on enable; verify the root and macOS guides match the corrected behaviour.
- [ ] 2.7 Make the document text view and text container track the scroll view's current width so log wrapping updates after narrower and wider window resizes; verify with a real-window resize regression that also preserves the log content.

## 3. Integration verification

- [x] 3.1 Run the complete Swift test suite and `npx openspec validate --all --strict`; verify all tests and specification validation pass.
- [x] 3.2 Rerun the complete Swift test suite and strict OpenSpec validation, and refresh the PR evidence; verify all checks pass and the capture shows the checked checkbox and scrolled content.
- [ ] 3.3 Rerun the complete Swift test suite and strict OpenSpec validation after the resize fix; verify all local and PR checks pass on the final HEAD.

## Workflow follow-up

- Archive this OpenSpec change before merging so `openspec/specs/engine-log-viewer/spec.md` is updated.
