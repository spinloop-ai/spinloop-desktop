# Design

## Context

`MenuBarController` compares menu-presentable snapshots before rebuilding. The first submenu fix tracks open menu identities and installs delegates on Engines and Aliases, but it defers every changed snapshot while any menu is open. Polling therefore fetches fresh metrics without updating the visible statistics. Rebuilding the whole menu would update them but destroy the open submenu.

## Goals / Non-Goals

**Goals:**

- Update existing engine statistics on every changed poll while preserving menu, submenu, item, and chart-view identities.
- Omit chart rows with no current value and no non-nil history sample while retaining history-only rows.
- Emit supplementary text only for available ETA, request, and generation-token values, without chart-backed resource duplicates.
- Preserve the menu’s native glass material behind chart content on every supported macOS version.
- Keep structural and non-engine presentation changes deferred until all open menus close.
- Retain the existing polling interval, daemon requests, and nested-menu callback tracking.

**Non-Goals:**

- No live insertion, removal, or reordering of menu items.
- No custom `NSGlassEffectView` hierarchy or deployment-target change; the existing menu supplies the material.
- No changes to daemon APIs, authentication, engine actions, or window presentation.

## Decisions

### Filter unavailable rows at the presentation boundary

`MetricChartPresentation.rows` will return only rows with a current value or at least one non-nil history sample. This removes dead CPU, memory, GPU, Speed, and Prompt rows consistently from snapshots and rebuilt menus. History-only rows remain available for stopped engines. A row appearing or disappearing changes chart labels and therefore follows the existing structural deferral path rather than mutating an open menu.

### Generate only available supplementary text

`MenuPresentation.metricsLines` will return only available ETA, requests-in-flight, and generation-token lines. The controller will consume these lines directly instead of filtering resource strings by prefix. Chart-backed CPU, memory, GPU, Speed, and Prompt text will no longer be emitted, so named GPUs cannot duplicate their charts and unavailable supplementary values produce no row. Identity and uptime presentation remain unchanged. Supplementary line count changes remain structural and use the deferred rebuild path.

### Separate live engine values from menu structure

Treat engine headings, identity, uptime, chart values, metric-line values, and the running count as live presentation. Treat engine count/order, action identity, chart labels, metric-line count, aliases, connection state, lifecycle messages, and error/status layout as structure.

When a new snapshot differs only in live values, update the existing items and set the rendered snapshot to the new value. If anything structural also differs, retain the current items and store the latest pending snapshot for a rebuild after the last menu closes. A later snapshot that can be represented entirely through live updates clears that pending rebuild.

### Address presentation items by metadata

Tag engine heading, identity, uptime, chart, and metric-line items with their engine index and row kind when building the submenu. Live updates use that metadata rather than fixed item offsets, so action items and separators are not mistaken for statistic rows. Compatibility checks still require the same engine actions, chart labels, and metric-line counts before any in-place update.

### Preserve native menu material

Remove `NSColor.controlBackgroundColor` and the bounds fill from `MetricChartView.draw`. Labels, gauges, and sparklines continue drawing directly in the existing view, while untouched pixels remain transparent so the menu’s native material shows through. This avoids nesting additional glass effects inside an already-translucent menu and requires no availability checks. A rendering regression test will inspect an untouched corner pixel for zero alpha.

### Redraw existing chart views

Add an update method to `MetricChartView` that replaces its value-type row, refreshes its tooltip, and calls `needsDisplay` when the row changes. Accessibility text remains derived from the current row. The view itself stays attached to the same menu item; no replacement view or menu update cycle is required.

### Track menu identity independently

Keep the set of open menu object identities and the Engines/Aliases delegates from the first fix. A child close removes only its own identity, and a queued flush runs only when no menus remain open. Live updates do not depend on close callbacks.

## Risks / Trade-offs

- **[AppKit visible-item invalidation]** Text and custom views need explicit updates → assign item titles and invalidate changed chart views; tests assert value, tooltip, identity, and redraw state.
- **[Structure changes during polling]** GPU rows or metric lines can appear or disappear → classify these as structural and defer them rather than partially mutating an open menu.
- **[Out-of-order callbacks]** A parent or child close may arrive after another menu opens → remove only the reported identity and check the set again on the main queue before flushing.
- **[Continuous metrics]** Every poll can produce a new snapshot → update only existing values and retain only the latest pending structural snapshot.

## Migration Plan

No persisted state or API migration is required. The next app build keeps the five-second polling and open-submenu identity guarantees, refreshes visible statistics in place, omits unavailable rows without duplicating named resources, and preserves native menu material behind charts. Rollback restores the previous presentation and controller.
