# Spec Delta

## MODIFIED Requirements

### Requirement: Settings window owns connection paths
The app SHALL provide a native **Settings…** window containing non-credential fields for the Spinloop CLI path, configuration directory, UDS socket path, and HTTP(S) daemon URL. Saving SHALL validate and apply the selected connection and configuration before persisting those non-credential values, without persisting tokens or other credentials. If validation or application fails, previous persisted values SHALL remain unchanged. The standalone config-directory panel SHALL no longer be offered.

#### Scenario: Native settings fields
- **WHEN** the user opens **Settings…**
- **THEN** a native window presents CLI, configuration directory, socket path, and daemon URL fields

#### Scenario: Settings save applies connection
- **WHEN** the user saves valid non-credential settings
- **THEN** the app applies the selected transport and configuration and persists the applied values without storing a token

#### Scenario: Failed apply preserves previous preferences
- **WHEN** validation or application of edited settings fails
- **THEN** the app presents a sanitised error, keeps Settings open, and leaves every previous persisted connection value unchanged

#### Scenario: Edited clear overrides an environment URL
- **WHEN** the environment provides an HTTP(S) daemon URL and the user edits then clears the daemon URL field
- **THEN** the app applies and persists an explicit empty value that selects UDS, while an untouched environment placeholder remains unpersisted

#### Scenario: Settings replaces path panel
- **WHEN** the menu is rebuilt
- **THEN** it offers **Settings…** and does not offer the standalone **Choose Config Directory…** panel
