# Tasks

## 1. Chart presentation split

- [x] 1.1 Replace `MetricChartPresentation.rows(_:)` with `machineRows(_:)` (merged host history by timestamp, first-reporter current values, GPU rows from current and historical indexes) and `engineRows(_:)` (speed and prompt only), keeping the omission and gap rules; verify core tests cover merged overlapping and disjoint windows, first-reporter current values, stopped-engine history contribution, and row omission

## 2. Engines submenu restructure

- [x] 2.1 Add the machine chart section once at the top of the **Engines** submenu with a disabled **Machine** heading, and reduce per-engine sections to engine-only charts; verify menu tests cover machine section presence and absence, chart placement, and that engine sections carry no host rows

## 3. Live menu updates

- [x] 3.1 Include machine charts in the snapshot, live in-place updates, and the structural-deferral check; verify tests cover machine chart views updating in place while a submenu is open and a machine row appearing or disappearing deferring the rebuild until menus close

## 4. Documentation and verification

- [x] 4.1 Document the machine section, merged history, and per-engine charts in `macos/README.md`; verify the documented behaviour matches the tests
- [x] 4.2 Run the full Swift test suite and strict OpenSpec validation; verify all pass