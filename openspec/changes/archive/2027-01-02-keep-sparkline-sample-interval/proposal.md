# Proposal

## Why

Sparklines stretch their samples across the full chart width: with three retained samples, a three-point line spans the whole width, so the horizontal distance between samples depends on how many samples happen to be retained. A short history therefore looks identical to a full history window, and the spacing between points carries no information about the sample interval.

## What Changes

- Draw sparkline samples at a fixed interval instead of stretching them: the 60 most recent samples span the full chart width, with the newest sample at the right edge.
- When fewer than 60 samples are retained, the line occupies only the right-hand part of the width that matches its sample count; the remaining width stays empty.
- When more than 60 samples are retained, only the 60 most recent are drawn, so the oldest samples scroll off the left edge as new samples arrive.
- Replace the single-sample centring special case: a lone sample draws at the right edge like any other newest sample.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: add the fixed sparkline sample interval requirement — right-anchored layout, 60-sample full-width capacity, oldest-sample scrolling — which the **Metrics** window inherits because its charts are computed with the same rules as the submenu sections.

## Impact

Changes `MetricChartView`'s sparkline geometry, shared by the **Engines** submenu and the **Metrics** window. No data, presentation, daemon-contract, or colour/threshold changes: gaps stay gaps, per-sample threshold colours are unchanged, and the accessibility summary keeps describing the full retained history.