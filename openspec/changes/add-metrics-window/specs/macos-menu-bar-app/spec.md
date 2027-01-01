# Spec Delta

## ADDED Requirements

### Requirement: Show Metrics command in the menu
The application SHALL provide an enabled top-level **Show Metrics** command as the first menu item, followed immediately by a separator before the daemon lifecycle and connection status items. The command SHALL be enabled whether or not the daemon is connected; the metrics window explains the no-data states itself.

#### Scenario: Command present when connected
- **WHEN** the daemon is connected and running and the menu is built
- **THEN** the first item is enabled **Show Metrics**, the second is a separator, and **Stop Spinloop** and **Daemon: running** follow

#### Scenario: Command present when not connected
- **WHEN** the daemon is not connected and the menu is built
- **THEN** the first item is enabled **Show Metrics** and the second is a separator before **Start Spinloop** and the connection status items

## MODIFIED Requirements

### Requirement: Native windows activate and come forward
When the user opens Settings, Logs, Metrics, or another native window from the menu, the application SHALL activate itself and order the requested window in front and make it key, even when another application or window was active. Reopening an existing window SHALL bring that same window forward rather than create a duplicate.

#### Scenario: Accessory app is not active
- **WHEN** the menu-bar accessory application is not the active application
- **THEN** it is activated before the requested window is ordered front and made key

#### Scenario: Existing window is reopened
- **WHEN** Settings, Logs, or Metrics is opened again while its window already exists
- **THEN** the same window is activated, ordered front, and made key without a duplicate window being created

### Requirement: Native windows open centred
When Settings, About, Logs, or Metrics is presented, the application SHALL centre the window on the screen before ordering it in front and making it key.

#### Scenario: All native windows are centred
- **WHEN** Settings, About, Logs, or Metrics is presented
- **THEN** the window is centred before it is ordered in front and made key

### Requirement: Application keyboard and focus behavior
All native window and menu actions SHALL be reachable and operable with a keyboard alone, with logical focus order, visible focus, and no keyboard trap. Custom controls SHALL preserve standard editing, selection, and activation behavior.

#### Scenario: Keyboard user completes native window tasks
- **WHEN** a keyboard-only user navigates Settings, About, Logs, and Metrics
- **THEN** every required field, destination, button, link, and log action is reachable and operable in a logical order

#### Scenario: Focus remains predictable
- **WHEN** a pane, window, or asynchronous status changes
- **THEN** focus follows the user's action or validation requirement and is never trapped or moved solely because of a background update

#### Scenario: Website activation is scoped to link focus
- **WHEN** About metadata has focus and the user presses Space
- **THEN** the website does not open, and standard activation opens it exactly once only when the link itself is focused