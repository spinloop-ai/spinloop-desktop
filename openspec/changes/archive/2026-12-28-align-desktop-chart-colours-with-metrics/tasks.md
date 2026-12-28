# Tasks

## 1. Chart presentation policy

- [x] 1.1 Add the computed utilisation-threshold classification to `MetricChartRow` and verify presentation tests cover CPU, memory, named-GPU, speed, and prompt rows with `swift test --filter MetricChartPresentationTests`.
- [x] 1.2 Add focused tests for the 80% and 90% boundaries and for neutral non-utilisation rows, and verify they pass with the core test suite.

## 2. AppKit chart colours

- [x] 2.1 Implement Spinloop-aligned gauge and per-sample sparkline colour helpers in `MetricChartView`, preserving neutral colours for speed, prompt, missing values, and invalid scales; verify `swift test --filter MetricChartViewTests` passes.
- [x] 2.2 Verify historical sparkline samples retain their own colours, missing samples remain gaps, and the existing transparency and archive tests still pass.

## 3. Documentation and integration verification

- [x] 3.1 Update `macos/README.md` with the resource gauge and sparkline threshold behaviour and verify the documented boundaries match the implementation.
- [x] 3.2 Run the complete Swift test suite and `openspec validate --all --strict`, and verify both complete successfully.

## Workflow follow-up

- Archive the approved OpenSpec change after review and before merging, then verify the updated main specifications.
