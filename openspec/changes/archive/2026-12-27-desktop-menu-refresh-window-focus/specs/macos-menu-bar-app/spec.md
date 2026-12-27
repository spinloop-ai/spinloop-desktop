# Spec Delta

## ADDED Requirements

### Requirement: Stable menu during daemon polling
The application SHALL continue polling the daemon, but a poll that produces no change in menu-presentable state SHALL NOT remove, replace, or rebuild the existing menu items or submenus. A periodic refresh SHALL NOT destroy an open top-level menu or submenu; if the visible state has changed while it is open, the application SHALL defer rebuilding until the menu closes and then render the latest state.

#### Scenario: Unchanged poll preserves menu identity
- **WHEN** a successful poll returns the same aliases, instances, metrics, connection state, and visible messages as the previous render
- **THEN** the existing menu item and submenu instances are retained and no redundant menu reconstruction occurs

#### Scenario: Changed metrics do not close an open submenu
- **WHEN** new metrics arrive while an engine or alias submenu is open
- **THEN** the open submenu remains intact and the changed presentation is applied after the menu closes

#### Scenario: Closed menu renders changed state
- **WHEN** daemon data changes while no menu is open
- **THEN** the menu is rebuilt once with the latest state

### Requirement: Native windows activate and come forward
When the user opens Settings, Logs, or another native window from the menu, the application SHALL activate itself and order the requested window in front and make it key, even when another application or window was active. Reopening an existing window SHALL bring that same window forward rather than create a duplicate.

#### Scenario: Accessory app is not active
- **WHEN** the menu-bar accessory application is not the active application
- **THEN** it is activated before the requested window is ordered front and made key

#### Scenario: Existing window is reopened
- **WHEN** Settings or Logs is opened again while its window already exists
- **THEN** the same window is activated, ordered front, and made key without a duplicate window being created
