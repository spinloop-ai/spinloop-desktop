# Design

## Context

The package targets macOS 13 and uses AppKit throughout. The current Settings sidebar uses custom buttons, fixed selection colours, and rounded cards. An adversarial review against the pinned HIGAgentSkills references and live Apple guidance confirmed that native Settings toolbar panes are appropriate, but also found independent draft-preservation, save-ordering, menu-integration, About-availability, and Logs request-isolation defects. See `proposal.md` for scope and the capability deltas for observable contracts.

## Goals / Non-Goals

**Goals:**

- Use standard AppKit window, toolbar, menu, text, and button behavior with semantic colours and restrained native spacing.
- Preserve every existing connection field, placeholder, validation, Save/Cancel, version, website, and centred-window contract.
- Make window state and asynchronous behavior reliable under reuse, failure, and connection changes.
- Add behavioral and accessibility-focused tests plus visual evidence; distinguish automated checks from manual VoiceOver and running-app acceptance.

**Non-Goals:**

- No new dependencies, credential fields, connection-resolution changes, daemon API changes, or engine lifecycle changes.
- No persisted toolbar destination: restoration lasts for the current app session only.
- No localization program, icon-production migration, menu-bar-extra redesign, or change to the centred-on-presentation policy.
- No claim of VoiceOver, Accessibility Inspector, Full Keyboard Access, or packed-app acceptance without actually performing those checks.

## Decisions

### Use a native single-selection Settings toolbar

Use a titled, closable, content-sized Settings window with unified title/toolbar chrome and no minimize, zoom, or resize affordance, matching the Settings-specific guidance that panes fit their content. Install a visible, noncustomizable `NSToolbar` with a native `NSSegmentedControl` in a single toolbar item for **Spinloop** and **Daemon Connection**. Use the control’s native selected-segment state and action rather than relying on version-dependent `NSToolbarItemGroup` rendering. Retain the original toolbar-group property only as a selection-state compatibility mirror; it is not inserted into the toolbar.

Switch a dedicated content host between the two pane views rather than using `NSTabView`: Save and Cancel remain global across both panes, while tab-view guidance favors self-contained pane controls. Do not duplicate the destination in a large detail title and card heading. Update `window.title` for the visible pane and retain the selected destination only in controller memory. A reused controller restores that pane after close/reopen; a new app process starts with **Spinloop**.

The toolbar, native selection, semantic accent behavior, standard grouped forms, and shared stack layout replace the custom sidebar buttons, hard-coded blue/white selection, fixed split pane, and rounded `NSBox` cards. A native split-view sidebar remains rejected for only two small settings groups.

### Preserve drafts and make saving transactional

Track whether Settings has been created and whether its window is visible. Re-presenting a visible window only activates and orders it forward: do not repopulate fields, clear errors, change selection, or move focus. After Cancel/close, the next opening repopulates from persisted values and defaults and clears stale validation state.

Normalize field input once while preserving the explicit-empty daemon-URL distinction. Resolve and validate first, call the existing apply closure second, and mutate the four preference keys only after apply succeeds. A resolver or apply failure leaves all previous defaults unchanged, keeps the window open, and presents the existing sanitised error. Save closes the window only after successful apply and persistence.

Map validation failures to their field and destination. On failure, select the necessary pane, focus the offending field, and associate the error with it instead of leaving the user on an unrelated pane.

### Install a minimal native application menu

Install `NSApp.mainMenu` during application setup while retaining `LSUIElement` and the existing status-item menu. Provide:

- **App:** About Spinloop Desktop, Settings… with Command–Comma, and Quit Spinloop Desktop with Command–Q.
- **Edit:** standard Undo/Redo, Cut/Copy/Paste, and Select All commands through the responder chain.
- **View:** equivalents for both Settings toolbar destinations.
- **Window:** Close with Command–W and Bring All to Front.

Route actions through one controller path so a keyboard command and its menu/toolbar equivalent cannot invoke Save, pane selection, or window presentation twice. Keep daemon commands in the status menu and preserve the monochrome template icon. The application and status menu hierarchies share identity-based open-menu tracking: existing engine values update in place while any menu is open, structural changes wait until the entire hierarchy closes, and announcement delivery uses that same guard.

### Make About independent of daemon validity

Always present the reusable About window from `showAbout()`. Pass valid daemon state only when configuration resolution succeeds; otherwise show **Unavailable** for the daemon version and perform no ping or fallback network request. Preserve the bundle-derived desktop version, exact `https://spinloop.ai` destination, selectable metadata, sanitised failures, and approved artwork.

Expose the website as an accessible link with its destination name and keyboard/pointer activation through the same action. Test the actual button’s `performClick`, not only a direct controller method. Retain the compact native identity and metadata hierarchy without adding localization-dependent fixed geometry.

### Isolate Logs requests and native layout

On client replacement, cancel outstanding full and incremental follow work, advance the request generation, and invalidate visible content so it cannot be mistaken for current-connection output. Capture the client locally for each request and check both generation and cancellation before applying success or error state. A later Show/Refresh uses the new client and selected instance. Manual loading remains on demand only while Follow Logs is off; the upstream offset-based Follow Logs task retains append, empty-response, stale-offset, and cancellation behavior.

Replace absolute scroll/button frames with Auto Layout, standard margins, a content-filling scroll view, a leading Follow Logs checkbox, a trailing standard Refresh button, and a tested minimum window size. Preserve wrapping at the current width and the checkbox's checked state and keyboard path. Keep manual log loading on demand and sanitised while following is disabled. Expose loading, content, missing-log, follow, and error changes through accessibility status relationships or generic announcements.

### Establish accessibility relationships explicitly

Use native controls first. Give every Settings field an accessible name matching its visible label, expose toolbar selected state through the native control, and establish heading/error relationships where AppKit requires them. Move focus only for user navigation or validation correction. Announce pane and asynchronous status changes without stealing focus.

Property tests supplement rather than replace behavioral journeys. Manual VoiceOver, Accessibility Inspector, Full Keyboard Access, appearance, and full-chrome checks remain explicit verification steps and are not inferred from view hierarchy alone.

### Verify behavior and premium presentation separately

Add journeys for visible draft reuse, Cancel/reopen, throwing apply, hidden-field validation, pane restoration, actual menu/key commands, website button activation, and delayed old-client log responses. Retain existing placeholder, persistence, daemon, version, link, and window-identity tests.

Capture complete window chrome where the host permits it in light and dark appearances and inspect native spacing, selection, and hierarchy. Record any unavailable visual or assistive-technology checks rather than claiming acceptance. Run the full Swift suite and strict OpenSpec validation before updating draft PR #10.

### Complete a full-application accessibility pass

Audit and remediate the entire native interface rather than treating Settings labels as sufficient. Give the status-item button an explicit application name, help, and menu-button semantics while keeping the template artwork decorative. Use native menu items with visible titles, enabled state, and key equivalents. For `MetricChartView`, expose an accessible summary containing the current value and available range, trend, and missing-sample information; missing data must not become zero, and a verbose point-by-point reading is not required.

Complete the Settings label relationships and native selection behavior, expose the About website with link role and destination help, and give Logs content, Follow Logs, and Refresh explicit names, roles, checked state, and keyboard paths. Where custom containers obscure natural ordering, provide `accessibilityChildrenInNavigationOrder`; otherwise retain AppKit's native order. Define initial focus, focus after pane/window changes, and focus restoration after Close without trapping keyboard users.

Inject announcement closures for deterministic tests of connection, daemon-version, metrics, log, pane, and validation updates. Unchanged polls must not repeatedly announce or move focus, and every announcement remains sanitised. Automated tests cover names, roles, values, relationships, selected states, keyboard/action paths, and announcement requests. The README records a manual checklist for VoiceOver and rotor navigation, Accessibility Inspector, Full Keyboard Access, Voice Control names, appearance/contrast variants, and display scaling; unperformed checks remain explicitly unclaimed.

### Harden behavior found by adversarial review

Track daemon URL editing separately from normalization. Untouched environment placeholders remain unpersisted, while an edited-then-cleared field applies and stores an explicit empty value that selects UDS. Reconcile remembered focus with the selected pane and update accessibility navigation order on every destination change so hidden controls are neither focused nor exposed.

Preserve original public initializer and method signatures with convenience overloads; compile-only function-reference tests guard them. Use responder-chain `undo:` and `redo:` selectors and an isolated action recorder instead of the system pasteboard. Remove the About website's global Space equivalent and verify that metadata focus cannot open the link.

Use generic daemon-version and log-status announcements without daemon-controlled version strings or instance IDs. Propagate one announcement recorder to newly created child controllers. Compare metric-bearing fields separately from uptime and suppress uptime-only delivery. Keep daemon-version and alias-reference-only changes out of menu presentation equality so they do not rebuild menu identities, and suppress engine running-count, metrics, and stale-state deltas after disconnect. Track main and status menu hierarchies by identity and queue menu snapshot announcements until the app is active and the entire hierarchy has closed. Deliver only the current rendered snapshot, so a failure followed by a revert cannot announce stale state, and advance bookkeeping only after successful delivery. Child-controller announcements post only while the app is active. Compute chart trend from the latest two valid samples and report trailing gaps.

## Risks / Trade-offs

- **Toolbar rendering and selection differ across macOS versions** → use an explicit `NSSegmentedControl` in one toolbar item, route its action from the sender's selected segment, keep full labels and synchronized compatibility state covered, and retain running-app visual review on the macOS 13 target and current macOS.
- **Apply-first ordering can expose partial external side effects** → preserve the existing apply contract, test throwing applies before preference mutation, and do not attempt a distributed transaction across daemon and UserDefaults.
- **Menu and toolbar actions can double-fire** → centralize action routing and test that each user command invokes exactly one action.
- **Headless AppKit tests can miss chrome and accessibility behavior** → use property/journey tests for regression detection and require running-app visual and assistive-technology review for acceptance.
- **Global actions across panes can hide validation context** → always reveal and focus the offending field and keep Save/Cancel outside the switching content host.

## Migration Plan

No connection preferences are migrated and no toolbar destination is persisted. Existing saved values remain unchanged until a successful Save. Failed applies leave earlier values untouched. Rolling back restores the previous presentation and request handling without changing saved configuration or daemon behavior.
