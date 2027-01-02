# Design

## Context

`MetricChartView.drawSparkline(in:)` maps sample index `i` of `n` to `rect.minX + rect.width * i / (n - 1)`, so the first and last drawn samples always land on the two edges. Samples come from the daemon's retained `history` arrays (merged by timestamp for the machine rows), whose length grows with uptime and is capped by the daemon, not by the app. The same view draws the sparklines in the **Engines** submenu and the **Metrics** window.

## Goals / Non-Goals

**Goals:**

- Keep the horizontal interval between adjacent samples constant regardless of how many samples are retained.
- Keep the newest sample at the right edge so the chart reads as time flowing left to right and scrolls naturally once full.

**Non-Goals:**

- No change to the sample data, merge rules, gap handling, per-sample threshold colours, gauges, or accessibility summaries.
- No daemon change; the app keeps drawing whatever history the daemon returns.

## Decisions

### Fixed interval with a 60-sample capacity

Consecutive samples sit `rect.width / 59` apart, so 60 samples span the full width. The capacity is a desktop-side constant (`MetricChartView.sparklineMaxSamples = 60`) because the daemon's retention cap is not part of this repo's contract. The interval scales with the chart width, so the menu's narrower charts and the window's wider charts keep the same sample capacity.

### Right-anchored placement

The newest sample sits at `rect.maxX` and earlier samples extend leftwards at the fixed interval: `x = rect.maxX - step * (visibleCount - 1 - offset)`. With fewer samples than the capacity, the line occupies the right-hand part of the width and the rest stays empty. A single sample therefore sits at the right edge instead of the view's middle.

### Truncation keeps the most recent samples

The drawing uses `row.samples.suffix(sparklineMaxSamples)`. Truncating the raw timeline (gaps included) keeps each visible sample at its true interval position, so gaps stay gaps and a history longer than 60 samples scrolls by dropping the oldest samples.

### Testable layout function

The position calculation moves into a static `sparklinePoints(for:in:)` returning each drawn sample's index, position, and value. `draw(_:)` keeps the existing path and per-sample dot rendering, keyed on index adjacency so gaps still break the line.

## Risks / Trade-offs

- **[Empty width for short histories]** A brand-new engine with a handful of samples leaves most of the sparkline width empty → accepted: the empty width is the honest representation of the fixed interval, and it fills as history accumulates.
- **[Daemon retention under 60]** If the daemon retains fewer than 60 samples, the chart never spans the full width → accepted: the interval stays constant, which is the point of the change.
- **[Older samples hidden]** Histories longer than 60 samples no longer show their oldest samples → accepted: the accessibility summary still describes the full retained history, and the current gauges are unaffected.

## Migration Plan

No persisted state or contract changes. Rollback is the previous desktop app bundle. The change is archived only after strict OpenSpec validation and the Swift test suite pass.