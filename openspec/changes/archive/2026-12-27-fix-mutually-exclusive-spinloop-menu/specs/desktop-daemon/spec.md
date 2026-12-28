# Spec Delta

## ADDED Requirements

### Requirement: Lifecycle menu actions are mutually exclusive
For the default local UDS configuration, the menu SHALL show exactly one of **Start Spinloop** or **Stop Spinloop**, selecting the action that matches whether an app-owned daemon child is running.

#### Scenario: App-owned daemon is running
- **WHEN** the app owns a running daemon child
- **THEN** **Stop Spinloop** is shown and **Start Spinloop** is hidden

#### Scenario: No app-owned daemon is running
- **WHEN** the app-owned daemon is idle
- **THEN** **Start Spinloop** is shown and **Stop Spinloop** is hidden

#### Scenario: App-owned daemon is stopping
- **WHEN** the app-owned daemon child is stopping
- **THEN** **Stop Spinloop** is shown but disabled and **Start Spinloop** is hidden
