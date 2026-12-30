# Proposal

## Why

The daemon samples CPU, memory, and GPU at the machine level and attaches the same host figures to every engine instance's metrics, so the **Engines** submenu currently repeats identical machine charts under every engine. Engine-specific figures — generation speed, prompt progress, tokens — are buried among host rows that say the same thing for every engine on the machine.

## What Changes

- Show machine-level CPU, memory, and GPU gauges and sparklines once, at the top of the **Engines** submenu, above the per-engine sections. Machine history merges the retained history of every reported engine by timestamp, so the machine sparklines span the union of the engines' windows with each timestamp shown once.
- Per-engine sections keep their heading, identity, uptime, supplementary text, and actions, but now show only the engine's own charts: generation speed and prompt progress.
- Split the chart presentation in `SpinloopDesktopCore` into machine rows (merged across engines) and engine rows (per engine), replacing the single per-engine row set.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: the **Engines** submenu presents machine-level charts once at the top, merged across engines, with per-engine sections below carrying only engine-specific charts.

## Impact

Changes the Swift AppKit menu controller (snapshot, rebuild, and live-update logic) and the core chart presentation. No daemon endpoint, contract, credential handling, or Settings change. Menu stability rules are unchanged: unchanged polls keep menu identity, and structural changes still defer until all open menus close.