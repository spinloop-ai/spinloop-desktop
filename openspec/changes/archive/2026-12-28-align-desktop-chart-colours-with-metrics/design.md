# Design

## Context

`MetricChartView` currently paints every current gauge fill and sparkline with `NSColor.controlAccentColor`. `MetricChartRow` already distinguishes percentage rows from generation-speed rows, and the presentation layer creates the CPU, memory, GPU, speed, and prompt rows. The Spinloop dashboard/metrics renderer supplies the reference behaviour: resource gauges use green/yellow/red at 80%/90%, resource sparkline samples use neutral/yellow/red per point, and speed and prompt trends do not use utilisation thresholds.

## Goals / Non-Goals

**Goals:**

- Make the desktop resource chart colours match the Spinloop dashboard/metrics boundaries, including exact 80% and 90% boundary behaviour.
- Preserve missing-sample gaps, unavailable current values, transparent chart backgrounds, and existing menu update behaviour.

**Non-Goals:**

- Changing metrics models, daemon contracts, chart row shapes, polling, or menu structure.
- Adding threshold colouring to generation-speed or prompt-progress trends.

## Decisions

- **Keep the chart row Codable shape stable.** Add a computed `usesUtilisationThresholds` presentation property to `MetricChartRow`: percentage rows are utilisation rows except the existing exact `Prompt` row; tokens-per-second rows are neutral. This avoids a new persisted field and avoids prefix matching that could misclassify named GPUs.
- **Use two AppKit colour helpers.** A gauge helper returns green below 80%, yellow at 80% through 90%, and red above 90%. A sparkline helper returns the neutral accent below 80%, yellow at 80% through 90%, and red above 90%. Both return the neutral accent for non-utilisation rows or an invalid drawing scale.
- **Colour sparkline samples individually.** Draw the existing connecting geometry without allowing one path colour to determine every sample, and draw each available sample with its own threshold colour. Missing samples still break the path and are never converted to zero. The single-sample case retains its point rendering.
- **Keep labels and values unchanged.** Colour is presentation only; tooltips, accessibility text, row ordering, and live menu identity remain as they are.

## Risks / Trade-offs

- A continuous sparkline cannot give each point an independent path stroke colour → use per-sample point rendering alongside the connecting geometry so historical threshold crossings remain visible.
- Exact `Prompt` identification is a presentation invariant → cover resource, prompt, speed, and named-GPU rows in tests so a future row type cannot silently acquire the wrong policy.
- AppKit system colours vary with appearance → use semantic `NSColor` constants rather than hard-coded RGB values, matching the existing native UI approach.

## Migration Plan

No data or API migration is required. The next app build renders the new colours from the existing metrics response. Rollback restores the previous accent-coloured chart drawing without changing stored data or daemon behaviour.
