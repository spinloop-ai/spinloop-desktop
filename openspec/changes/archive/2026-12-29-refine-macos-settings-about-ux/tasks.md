# Tasks

## 1. Settings window

- [x] 1.1 Rebuild the Settings window with labelled Spinloop and Daemon Connection sections, aligned stack-based rows, consistent spacing, and standard Cancel and Save actions; verify the new Settings layout tests pass.
- [x] 1.2 Add Settings UI coverage for section order, field alignment, default and escape key equivalents, and unchanged field behaviour; verify `swift test --filter SettingsWindowControllerTests` passes.
- [x] 1.3 Document the Settings grouping and native action conventions in `macos/README.md`; verify the documentation matches the implemented window.

## 2. About window

- [x] 2.1 Rebuild the About window with a primary application title, aligned metadata rows, consistent spacing, and a borderless underlined website link; verify the new About layout tests pass.
- [x] 2.2 Add About UI coverage for hierarchy, link styling, retained version values, and website action behaviour; verify `swift test --filter AboutWindowControllerTests` passes.
- [x] 2.3 Update the About presentation documentation in `macos/README.md`; verify it describes the native hierarchy and link without changing the documented version or ping behaviour.

## 3. Integration verification

- [x] 3.1 Run the complete macOS Swift build and test suite; verify `swift build` and `swift test` pass from `macos/`.
- [x] 3.2 Validate the OpenSpec change and repository specs; verify `npx openspec validate --all --strict` passes.
- [x] 3.3 Review the final diff for unintended behaviour or files; verify only the window controllers, focused tests, documentation, and this change's planning artifacts are included.

## 4. Centred native windows

- [x] 4.1 Centre Settings, About, and Logs through the shared window presenter and verify `swift test --filter WindowPresentationTests` passes.
- [x] 4.2 Document centred native-window presentation in `macos/README.md` and verify it matches the shared behaviour.
- [x] 4.3 Rerun the full Swift tests, OpenSpec validation, and final diff review after the centring change; verify all checks pass.

## 5. System Settings-style settings layout (superseded history)

These completed tasks are retained as history and are superseded by the native toolbar work in section 6.

- [x] 5.1 Implement the Settings sidebar and master-detail content pane with grouped cards and verify the Settings layout tests pass.
- [x] 5.2 Add sidebar selection, content switching, and retained-field coverage and verify `swift test --filter SettingsWindowControllerTests` passes.
- [x] 5.3 Update the Settings documentation and rerun the full Swift tests, OpenSpec validation, and final diff review.

## 6. Native Settings toolbar and reliable state

- [x] 6.1 Replace the custom sidebar and cards with a visible, noncustomizable native single-selection toolbar, two content panes, pane-specific window titles, and app-session-only pane restoration; verify focused Settings toolbar tests pass on the macOS 13 deployment target.
- [x] 6.2 Preserve drafts, errors, selection, and focus when a visible Settings window is re-presented, and reset unsaved state after Cancel/close; verify both reopening journeys in `SettingsWindowControllerTests`.
- [x] 6.3 Normalize input once, apply valid settings before persisting them, and reveal and focus invalid fields across panes; verify resolver-failure, throwing-apply, normalization, and hidden-field validation tests.
- [x] 6.4 Add accessible field labels, native selected-state exposure, and pane/error relationships; verify focused accessibility tests and record which VoiceOver checks still require manual inspection.
- [x] 6.5 Update the Settings documentation and capture complete-chrome light/dark evidence; verify the documentation and evidence match the implemented toolbar window without claiming unperformed visual acceptance.

## 7. Native application menus

- [x] 7.1 Install minimal App, Edit, View, and Window menus with Command–Comma, toolbar-destination equivalents, standard editing commands, Close, and Bring All to Front while retaining the status menu and `LSUIElement`; verify menu structure and action-routing tests.
- [x] 7.2 Exercise Settings, pane, editing, and window commands through their actual menu/key paths exactly once and update the menu documentation; verify the focused menu tests and `macos/README.md` match the implementation.

## 8. About and Logs reliability and polish

- [x] 8.1 Keep About available with invalid daemon configuration, show Unavailable without daemon I/O, and expose the existing website through an accessible link action; verify invalid-configuration, zero-request, and actual `performClick` tests.
- [x] 8.2 Cancel and invalidate old Logs requests on client replacement, capture the requesting client, and rebuild the log layout with Auto Layout, a minimum size, and accessible status updates; verify delayed-old-client, resize, and sanitised-status tests.
- [x] 8.3 Update About and Logs documentation and visual evidence; verify retained version/website/manual-refresh and Follow Logs contracts, including incremental connection invalidation and empty/stale replacements, and clearly identify any manual checks not performed.

## 9. Full-application accessibility

- [x] 9.1 Remediate status-item, icon-alternative, main/status-menu, and metric-chart accessibility names, roles, values, enabled states, and chart history summaries; verify focused `AppBundleTests`, `MenuBarControllerTests`, and `MetricChartViewTests` coverage.
- [x] 9.2 Complete keyboard and focus behavior across Settings, About, Logs, and menus, including navigation order, About link semantics, and log content/Follow Logs/Refresh names, roles, checked state, and keyboard paths; verify actual action-path and focus regression tests.
- [x] 9.3 Add sanitised asynchronous accessibility announcements for connection, daemon-version, metrics, log, pane, and validation changes, with no repeated announcements or focus movement for unchanged polls, no misleading engine-state announcements after disconnect, and no version-only or alias-reference-only menu rebuilds; verify focused announcement and identity tests.
- [x] 9.4 Document the completed automated accessibility evidence and the manual VoiceOver, Accessibility Inspector, Full Keyboard Access, Voice Control, contrast, and display-scaling checklist in `macos/README.md`; verify completed and unperformed checks are reported separately and honestly.
- [x] 9.5 Perform the manual VoiceOver, Accessibility Inspector, Full Keyboard Access, Voice Control, contrast/appearance, display-scaling, and packaged-app acceptance checklist in `macos/README.md`; record actual results separately from automated evidence. User confirmed completion of the full manual checklist, including running-UI visual acceptance, for `c786c65` on 2026-12-29.

## 10. Integration verification

- [x] 10.1 Run `swift build` and the complete `swift test` suite from `macos/` on the rebased HEAD after the runtime toolbar correction; verify both pass without weakening existing behavioral coverage.
- [x] 10.2 Run `npx openspec validate --all --strict` on the rebased HEAD after the toolbar design update; verify all main specs and all three deltas in this change pass.
- [x] 10.3 Review the final diff, upstream archived specs, documentation, and running-UI evidence; update existing draft PR #10 with current screenshots and check CI; verify only approved files changed and unperformed manual checks are explicitly reported. User-confirmed running-UI visual acceptance was received for `c786c65` on 2026-12-29.
- [x] 10.4 Re-review the upstream Follow Logs and live-menu changes after rebasing; verify request isolation, live in-place updates, deferred structural changes, and announcement behavior have regression coverage.
- [x] 10.5 Correct the Settings toolbar to use an explicit native segmented control with full labels, sender-driven action routing, and synchronized selection; regenerate visual evidence and verify the focused and complete test suites.

## Workflow follow-up

- Archive `refine-macos-settings-about-ux` after review and before merging so all three main specifications are updated.
- Update existing draft PR #10 and check its CI status after local verification passes.
