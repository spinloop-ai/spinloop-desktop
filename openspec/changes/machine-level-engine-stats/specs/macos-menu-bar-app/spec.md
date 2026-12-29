# Spec Delta

## MODIFIED Requirements

### Requirement: Engine submenu presents inline metrics charts
The **Engines** submenu SHALL present machine-level CPU, memory, and GPU gauges and retained-history sparklines once, at the top of the submenu, above the per-engine sections. Machine history SHALL merge the retained history of every reported engine by timestamp, showing each timestamp once across the union of the engines' windows. Each per-engine section SHALL present only that engine's speed and prompt charts alongside its identity, uptime, and supplementary text. Rows with neither current nor non-nil history data SHALL be omitted. Supplementary text SHALL appear only when available, without duplicating chart-backed resources. Partial gaps SHALL never become zero.

#### Scenario: Machine charts appear once above the engine sections
- **WHEN** the connected daemon reports two running engines
- **THEN** the **Engines** submenu shows CPU, memory, and GPU machine charts once at the top
- **AND** each engine's section shows only its own speed and prompt charts, identity, uptime, and supplementary text

#### Scenario: Machine history merges engine histories by timestamp
- **WHEN** two engines report retained histories with overlapping and distinct timestamps
- **THEN** the machine sparklines show each timestamp once, spanning the union of both engines' windows
- **AND** a stopped engine's retained history continues to contribute machine samples

#### Scenario: Current values and retained history are shown
- **WHEN** metrics contain current figures, retained history, and a named GPU
- **THEN** the machine section shows the available gauges and sparklines and the engine sections show their supplementary values without a duplicate named-GPU text row

#### Scenario: No machine data omits the machine section
- **WHEN** no reported engine supplies machine figures or retained history
- **THEN** the **Engines** submenu shows no machine section

#### Scenario: Missing metrics do not become zero
- **WHEN** a chart row has no current value and no non-nil history samples, or a supplementary value is unavailable
- **THEN** the corresponding row is omitted rather than shown as zero or a dead unavailable row
- **AND** when only some values or samples are missing
- **THEN** the remaining values stay unavailable or gaps, never zero

#### Scenario: Stopped engine retains its history
- **WHEN** a stopped engine has no current resource figures but supplies retained history
- **THEN** its speed and prompt history rows remain visible and the machine charts include its retained samples
- **AND** rows without current or historical data are omitted