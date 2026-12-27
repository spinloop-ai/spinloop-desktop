# Spec Delta

## ADDED Requirements

### Requirement: Connected menu groups engine and alias controls
When a ping-verified daemon connection is active, the top-level menu SHALL contain an **Engines (N running)** submenu and an **Aliases** submenu. **Stop All Engines…** SHALL be in the engine submenu and **Reload Aliases** SHALL be in the alias submenu. While disconnected, these daemon submenus and their commands SHALL NOT be shown.

#### Scenario: Connected commands are grouped
- **WHEN** the daemon is connected and has aliases and engine instances
- **THEN** aliases and engines are in their respective submenus, with stop-all under Engines and reload under Aliases

#### Scenario: Disconnected submenus are hidden
- **WHEN** no successful ping establishes a daemon connection
- **THEN** neither daemon submenu nor its commands are shown, while local lifecycle, Settings, and Quit remain available

### Requirement: Engine submenu reports running count
The top-level engine submenu title SHALL report the number of engine instances whose daemon state is `running`; instances in other states SHALL NOT be counted.

#### Scenario: Running and stopped instances are counted differently
- **WHEN** the daemon reports two running instances and one stopped instance
- **THEN** the top-level title is **Engines (2 running)**

#### Scenario: No running instances are explicit
- **WHEN** the connected daemon has no running instances
- **THEN** the top-level title is **Engines (0 running)** and the submenu shows the empty or non-running engine state

### Requirement: Connection establishment precedes daemon data operations
Apart from the connection-establishment ping, the app SHALL NOT request aliases, instances, metrics, logs, or control operations until a successful authenticated ping. An expected initial disconnected state SHALL be presented as neutral connection status rather than an immediate error.

#### Scenario: Launch before a connection is established
- **WHEN** the app launches before a daemon connection is available
- **THEN** it does not request aliases, instances, metrics, logs, or controls and does not display an immediate connection error

#### Scenario: Connection recovery refreshes data
- **WHEN** a later ping succeeds
- **THEN** the app refreshes aliases and engine data and enables the connected submenus

### Requirement: Engine submenu presents inline metrics charts
For each engine, the submenu SHALL present current available gauges and, when daemon history is present, inline sparklines for CPU, memory, GPU, generation speed, and prompt progress. Missing current values or samples SHALL be shown as unavailable or gaps, never zero; retained history SHALL remain available for stopped engines when supplied.

#### Scenario: Current values and retained history are shown
- **WHEN** metrics contain current figures and retained history
- **THEN** the engine entry shows the current gauges and inline sparklines for each available series

#### Scenario: Missing metrics do not become zero
- **WHEN** a current figure or history sample is absent
- **THEN** the interface marks it unavailable or leaves a gap rather than plotting zero

#### Scenario: Stopped engine retains its history
- **WHEN** a stopped engine has no current resource figures but supplies retained history
- **THEN** the retained sparklines remain visible without inventing current values
