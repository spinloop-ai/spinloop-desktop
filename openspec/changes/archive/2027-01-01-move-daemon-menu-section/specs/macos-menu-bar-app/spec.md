# Spec Delta

## ADDED Requirements

### Requirement: Menu section order
When connected, the top-level menu SHALL order **Show Metrics**, one separator, **Engines** and **Aliases**, one separator, **Settings…** and **About…**, one separator, the daemon lifecycle and status rows, one separator, then **Quit Spinloop Desktop**. When disconnected, **Engines** and **Aliases** are omitted without leaving adjacent separators. The optional running-engine count remains above **Show Metrics**.

#### Scenario: Connected menu order
- **WHEN** the daemon is connected with no running engines and the app-owned daemon is running
- **THEN** the top-level order is **Show Metrics**, separator, **Engines (0 running)**, **Aliases**, separator, **Settings…**, **About…**, separator, **Stop Spinloop**, separator, **Quit Spinloop Desktop**

#### Scenario: Disconnected menu order
- **WHEN** the daemon is disconnected and a daemon error and connection-status row are visible
- **THEN** the top-level order is **Show Metrics**, separator, **Settings…**, **About…**, separator, **Start Spinloop**, the daemon error, **Not connected to a daemon**, separator, **Quit Spinloop Desktop**
- **AND** no separator appears between **Start Spinloop** and the daemon status rows

### Requirement: Menu separators are not duplicated
One separator SHALL immediately follow **Show Metrics**. The application SHALL NOT emit adjacent separator items in the top-level menu or any submenu.

#### Scenario: Running-engine status is present
- **WHEN** the running-engine count item is shown above **Show Metrics**
- **THEN** the item immediately after **Show Metrics** is still one separator

#### Scenario: Engine section already ends with a separator
- **WHEN** an engine section has appended its separator and **Stop All Engines…** is added
- **THEN** only one separator appears before **Stop All Engines…**

#### Scenario: Optional daemon rows or sections are absent
- **WHEN** optional lifecycle rows are absent or the disconnected menu omits **Engines** and **Aliases**
- **THEN** separator insertion does not produce adjacent separators
