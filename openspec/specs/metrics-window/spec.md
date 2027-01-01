# metrics-window Specification

## Purpose
Lets a desktop user keep the machine figures and every running engine's state, identity, uptime, speed and prompt charts, and supplementary figures open in a native window, updated in place from daemon polls, with a path to each engine's logs.

## Requirements

### Requirement: Metrics window shows machine and running-engine figures
Opening **Show Metrics** SHALL open a native macOS window titled `Metrics` that presents the machine CPU, memory, and GPU charts, followed by a section for every running engine with the heading `<instanceId> — running`, Identity and Uptime rows, that engine's speed and prompt charts, and its supplementary metric lines, computed with the same rules as the engine's submenu section. Stopped and crashed engines SHALL NOT receive a section while the daemon is connected.

#### Scenario: Window mirrors the submenu content
- **WHEN** the user opens **Show Metrics** while machine charts exist and running engines have identity, uptime, speed and prompt history, and supplementary metrics
- **THEN** the window shows the machine charts and, for each running engine, the same heading, Identity, Uptime, chart rows, and supplementary lines as that engine's submenu section

#### Scenario: Missing figures follow the submenu rules
- **WHEN** an engine has no speed or prompt data, or a supplementary figure is unavailable
- **THEN** the corresponding chart or line is omitted, and missing values or samples stay unavailable or gaps rather than becoming zero

#### Scenario: Stopped engines get no section
- **WHEN** a stopped engine still reports retained history while the daemon is connected
- **THEN** the window shows no section for that engine, while its submenu section still shows the retained history

### Requirement: Metrics window adapts to resizing and scrolls tall content
The metrics window SHALL open at 520×640 points with a minimum size of 420×320 points. It SHALL keep content top/leading aligned without stretching rows to fill surplus height, and SHALL scroll vertically when sections exceed the window while keeping its width unchanged.

#### Scenario: Many running engines scroll
- **WHEN** the running engines' sections are taller than the window
- **THEN** the window keeps its requested size and the content scrolls vertically

#### Scenario: Surplus height stays below the content
- **WHEN** the window is taller than its sections
- **THEN** the first section stays at the top margin and the extra space remains below the rows

#### Scenario: Narrow window wraps long metadata
- **WHEN** the window is at its minimum width and an engine identity is long
- **THEN** the metadata wraps within the content margins without horizontal scrolling or clipping

### Requirement: Metrics window updates in place while open
While the metrics window is open, each menu update SHALL push the latest snapshot to the window, replacing values in place without creating a second window, moving focus, or delivering new accessibility announcements beyond the existing menu-snapshot announcements.

#### Scenario: Poll updates the open window
- **WHEN** daemon metrics change while the window is open
- **THEN** the window's values, charts, and supplementary lines reflect the latest poll without the window being recreated or losing focus

#### Scenario: The running-engine set follows the daemon
- **WHEN** an engine starts or stops while the window is open
- **THEN** a section is added or removed for that engine in place, without the window being recreated

### Requirement: Metrics window explains its no-data states
When the daemon is disconnected, the metrics window SHALL state that it is not connected and hide all sections; when connected but no engine is running, it SHALL state that no engine is running. Reconnection or a starting engine SHALL restore the sections.

#### Scenario: Daemon disconnects
- **WHEN** the daemon disconnects while the window is open
- **THEN** the window states it is not connected and hides all sections

#### Scenario: No running engines
- **WHEN** the daemon is connected and reports only stopped or crashed engines
- **THEN** the window states that no engine is running

#### Scenario: Reconnection restores the window
- **WHEN** the daemon reconnects and reports running engines again
- **THEN** the window returns to the machine charts and the running engines' current figures

### Requirement: Metrics window opens each engine's logs
Every running engine's section header SHALL provide a trailing **View Logs…** button that opens the same native logs window for that engine as the menu's **View Logs…** action.

#### Scenario: Log action from the window
- **WHEN** the user activates **View Logs…** in an engine's section
- **THEN** the logs window opens for that section's instance ID with the same bounded-tail behaviour as the menu action
