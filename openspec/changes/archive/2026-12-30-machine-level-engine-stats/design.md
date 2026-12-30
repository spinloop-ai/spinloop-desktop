# Design

## Context

`MetricChartPresentation.rows(_:)` builds CPU, memory, GPU, speed, and prompt chart rows from a single engine's `EngineMetrics`, and `MenuBarController.rebuildMenu()` renders those rows under every engine section. The vendored contract defines `CpuStat` as whole-host CPU utilisation and `MemoryStat` as system memory, and the daemon retains one `history` array per engine whose `c`, `m`, and `g` fields are host readings while `s` and `p` are engine readings. Every engine on one daemon therefore reports the same current host figures, while each engine keeps its own history window (retained until its next start, surviving a stop).

## Goals / Non-Goals

**Goals:**

- Show machine-level CPU, memory, and GPU charts once at the top of the **Engines** submenu.
- Merge retained histories across engines by timestamp so the machine sparklines cover the union of windows.
- Keep per-engine sections limited to engine-specific charts (speed, prompt) plus identity, uptime, text, and actions.

**Non-Goals:**

- No daemon or contract change; the app keeps reading `/v1/engines/{instanceId}/metrics` per instance.
- No per-process resource attribution — the contract carries no per-engine CPU or memory figures.
- No change to threshold colours, chart views, menu stability rules, or the empty/disconnected states.

## Decisions

### Chart presentation split

Replace `MetricChartPresentation.rows(_:)` with two pure functions:

- `machineRows(_ metrics: [EngineMetrics?])` — takes every reported engine's metrics in menu order and returns CPU, memory, and GPU rows. Current values come from the first engine that reports them (they are identical across engines on one machine; first-non-nil is robust to partial replies). History merges all engines' samples grouped by timestamp: each merged sample takes the first non-nil `cpu`, `memoryPercent`, and `gpus` across engines at that timestamp, and merged samples sort oldest first. GPU rows come from the union of current and historical GPU indexes, as today, and a GPU memory row is kept only when it has current or sample data.
- `engineRows(_ metrics: EngineMetrics?)` — returns only that engine's Speed and Prompt rows, with the existing speed scale and omission rules.

Rows with neither a current value nor non-nil samples are omitted in both functions, and gaps stay gaps.

### Menu structure

`MenuSnapshot` gains `machineCharts: [MetricChartRow]`, built from all instances' metrics. `EngineMenuSnapshot.charts` becomes the engine-only rows. In `rebuildMenu()`, when `machineCharts` is non-empty the **Engines** submenu starts with a disabled **Machine** heading, the machine chart items, and a separator; the per-engine sections follow unchanged apart from their chart rows. Machine chart items carry their own metadata kind (heading, chart label) so live updates can find them; the expected presentation-item count includes the machine items.

### Live updates

`canUpdateLiveEnginePresentation` additionally requires the machine chart labels to be unchanged, so a machine row appearing or disappearing (for example a GPU first reporting) defers the rebuild until menus close, matching the existing structural rule. `updateLiveEnginePresentation` updates machine chart views in place from `snapshot.machineCharts`, matched by label.

## Risks / Trade-offs

- **[Merged history gaps]** Engines that ran at different times produce a machine history with gaps between windows → gaps stay gaps, never zero, per the existing rule.
- **[First-reporter current values]** If engines ever disagreed on host figures, the first reporter wins → the contract defines these figures as host-wide, so disagreement is not a supported state.
- **[Duplicate timestamps]** Overlapping engine histories share sampler ticks → samples are grouped by timestamp and shown once, so overlapping windows do not double-plot.

## Migration Plan

No persisted state or contract changes. Rollback is the previous desktop app bundle. The change is archived only after strict OpenSpec validation and the Swift test suite pass.