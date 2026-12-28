# Proposal

## Why

The desktop menu charts currently use the system accent colour for every gauge and sparkline, so resource pressure is not visible at a glance. Spinloop's dashboard and metrics views already define consistent 80%/90% utilisation thresholds; the desktop should present the same signals rather than introducing a separate colour policy.

## What Changes

- Align percentage resource gauges with Spinloop's green/yellow/red thresholds: green below 80%, yellow from 80% through 90%, and red above 90%.
- Align resource sparkline points with Spinloop's per-point thresholds: yellow from 80% through 90%, red above 90%, and the normal chart colour below 80%.
- Keep generation-speed and prompt-progress trends unthresholded, matching Spinloop's metrics behaviour, and preserve missing-value and native-menu-material behaviour.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: add the chart colour threshold requirement and scenarios for gauge and sparkline boundaries, including non-utilisation trend rows.

## Impact

Changes the Swift AppKit chart rendering and its tests, plus the macOS metrics documentation and the `macos-menu-bar-app` OpenSpec delta. No daemon API, metrics schema, credential handling, or engine lifecycle behaviour changes.
