# Tasks

## 1. Sparkline layout

- [x] 1.1 Replace the stretch-to-width x mapping in `MetricChartView` with the fixed-interval right-anchored layout: a static `sparklineMaxSamples` capacity of 60, a static `sparklinePoints(for:in:)` position function using the most recent samples, and drawing keyed on index adjacency so gaps still break the line; verify tests cover fixed spacing for short histories, full width at capacity, most-recent-only truncation beyond capacity, gaps keeping positions, and the right-edge single sample

## 2. Documentation and verification

- [x] 2.1 Document the fixed sample interval, right-anchored layout, and 60-sample capacity in `macos/README.md`; verify the documented behaviour matches the tests
- [x] 2.2 Run the full Swift test suite and strict OpenSpec validation; verify all pass