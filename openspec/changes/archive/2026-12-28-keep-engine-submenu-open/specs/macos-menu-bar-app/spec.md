# Spec Delta

## MODIFIED Requirements

### Requirement: Engine submenu presents inline metrics charts
For each engine, the submenu SHALL present available current gauges and retained-history sparklines for CPU, memory, GPU, speed, and prompt. Rows with neither current nor non-nil history data SHALL be omitted. Supplementary text SHALL appear only when available, without duplicating chart-backed resources. Partial gaps SHALL never become zero.

#### Scenario: Current values and retained history are shown
- **WHEN** metrics contain current figures, retained history, and a named GPU
- **THEN** the engine entry shows available gauges, sparklines, and supplementary values without a duplicate named-GPU text row

#### Scenario: Missing metrics do not become zero
- **WHEN** a chart row has no current value and no non-nil history samples, or a supplementary value is unavailable
- **THEN** the corresponding row is omitted rather than shown as zero or a dead unavailable row
- **AND** when only some values or samples are missing
- **THEN** the remaining values stay unavailable or gaps, never zero

#### Scenario: Stopped engine retains its history
- **WHEN** a stopped engine has no current resource figures but supplies retained history
- **THEN** history rows remain visible and rows without current or historical data are omitted

### Requirement: Stable menu during daemon polling
The application SHALL continue polling the daemon. An unchanged poll SHALL NOT rebuild menu items or submenus. While any menu is open, changed values in existing engine statistic items SHALL update in place without replacing those items or their submenu. Structural or other presentation changes SHALL be deferred until all open menus close, then rendered from the latest state.

#### Scenario: Unchanged poll preserves menu identity
- **WHEN** a successful poll returns the same aliases, instances, metrics, connection state, and visible messages as the previous render
- **THEN** the existing menu item and submenu instances are retained and no redundant menu reconstruction occurs

#### Scenario: Changed metrics do not close an open submenu
- **WHEN** new metrics arrive while an engine or alias submenu is open
- **THEN** the existing menu, submenu, item, and chart view instances are retained and their visible values update without waiting for the menu to close

#### Scenario: Closed menu renders changed state
- **WHEN** daemon data changes while no menu is open
- **THEN** the menu is rebuilt once with the latest state

## ADDED Requirements

### Requirement: Nested submenu lifecycle preserves stable polling
The application SHALL keep the redraw guard active while any top-level menu or submenu remains open and SHALL defer structural changes until all open menus close.

#### Scenario: Engines submenu closes before top-level menu
- **WHEN** the Engines submenu closes while the top-level menu remains open and new metrics arrive
- **THEN** the existing instances are retained and live values continue updating until the top-level menu closes

#### Scenario: Structural changes wait until all menus close
- **WHEN** engine rows, aliases, connection state, or other menu structure change while a menu or submenu is open
- **THEN** the existing structure remains intact and the latest structural presentation is applied after all open menus close

### Requirement: Chart panels preserve native menu material
Chart views SHALL NOT paint an opaque background over the menu’s native material, and their labels, gauges, and sparklines SHALL remain visible.

#### Scenario: Native glass remains visible behind charts
- **WHEN** a chart view draws within a menu with translucent native material
- **THEN** untouched pixels remain transparent so the native material shows through while the chart content remains visible
