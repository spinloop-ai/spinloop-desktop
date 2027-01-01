# Spec Delta

## ADDED Requirements

### Requirement: Running-engine status menu item
The application SHALL show one disabled top-level status item with a green circle icon immediately above **Show Metrics** when a ping-verified daemon reports running engines. The title SHALL be **1 engine running** for one and **N engines running** for N greater than one. It SHALL NOT show the item otherwise or show **Daemon: running**. Adding or removing it SHALL wait until all open menus close.

#### Scenario: One engine is running
- **WHEN** the connected daemon reports one running engine and the menu is built
- **THEN** the first item is the disabled **1 engine running** status with a green circle icon, the second is enabled **Show Metrics**, and the third is a separator

#### Scenario: Multiple engines are running
- **WHEN** the connected daemon reports two running engines and the menu is built
- **THEN** the first item is the disabled **2 engines running** status with a green circle icon, the second is enabled **Show Metrics**, and the third is a separator
- **AND** exactly one running-engine status item is shown and no **Daemon: running** item is shown

#### Scenario: No engines are running
- **WHEN** the connected daemon reports only stopped, crashed, idle, or otherwise non-running engines
- **THEN** no running-engine status item is shown and **Show Metrics** is the first item

#### Scenario: Daemon disconnects with a previously running engine
- **WHEN** a later ping fails after the status item was shown
- **THEN** the status item is removed and **Show Metrics** becomes the first item

#### Scenario: Running count changes between positive values
- **WHEN** the running count changes from one to two while a menu is open and no other menu structure changes
- **THEN** the existing status item is retained and its title updates to **2 engines running** in place
- **AND** the engine submenu title updates to **Engines (2 running)**

#### Scenario: Running state changes while a menu is open
- **WHEN** the last running engine stops or the first engine starts while any application or status menu is open
- **THEN** the existing menu hierarchy remains intact until every open menu closes
- **AND** the latest status-item visibility is then rendered

## MODIFIED Requirements

### Requirement: Show Metrics command in the menu
The application SHALL provide an enabled top-level **Show Metrics** command, followed immediately by a separator before **Settings…** and **About…**. The command SHALL be enabled whether or not the daemon is connected. It SHALL be the first menu item when no engines are running or the daemon is disconnected, and SHALL immediately follow the running-engine status item when at least one engine is running. The metrics window explains the no-data states itself.

#### Scenario: Command present when connected
- **WHEN** the daemon is connected and reports two running engines and the menu is built
- **THEN** the first item is **2 engines running**, the second is enabled **Show Metrics**, and the third is a separator before **Settings…** and **About…**
- **AND** no **Daemon: running** item is shown

#### Scenario: Command present when not connected
- **WHEN** the daemon is not connected and the menu is built
- **THEN** the first item is enabled **Show Metrics** and the second is a separator before **Settings…** and **About…**
