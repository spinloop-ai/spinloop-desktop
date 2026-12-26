# Spec Delta

## MODIFIED Requirements

### Requirement: Alias-based controls
The application SHALL populate engine controls from aliases returned by the connected daemon's `GET /v1/aliases` response and SHALL NOT read the machine-local `config.json` alias registry or require a hard-coded alias list.

#### Scenario: Registered aliases
- **WHEN** the connected daemon returns registered aliases
- **THEN** the application offers controls for those daemon-reported aliases in the returned order

#### Scenario: No registered aliases
- **WHEN** the connected daemon returns an empty alias array
- **THEN** the application presents the connected empty-alias state and does not read local aliases

#### Scenario: Disconnected daemon
- **WHEN** no successful ping establishes a daemon connection
- **THEN** the alias section is not shown and no local aliases are used

### Requirement: Stop controls remain available
The application SHALL provide instance stop and explicitly confirmed stop-all controls when the vendored multi-engine contract supports them and a ping-verified daemon connection is active; it SHALL NOT disable controls merely because a retired singular contract lacks instance identity.

#### Scenario: Multi-engine stop controls
- **WHEN** the active vendored contract defines instance stop and explicit stop-all and ping succeeds
- **THEN** the application enables the appropriate controls and enforces the confirmation policy

#### Scenario: Disconnected stop controls
- **WHEN** ping fails or no connection has been established
- **THEN** **Stop All Engines…** is not shown and instance stop is disabled, with no stop request sent

## ADDED Requirements

### Requirement: Ping gates daemon-dependent menu items
The application SHALL poll `GET /v1/ping` periodically, retain the returned daemon version for compatibility checks, and SHALL gate daemon-dependent menu items on a successful authenticated ping rather than merely a configured daemon address.

#### Scenario: Disconnected menu
- **WHEN** the app starts without a successful ping or a later ping fails
- **THEN** aliases and **Stop All Engines…** are hidden, other daemon-dependent actions are disabled, and a sanitised disconnected state is shown

#### Scenario: Local controls remain available
- **WHEN** the daemon is disconnected
- **THEN** app-owned daemon lifecycle controls, Settings, and Quit retain their existing behaviour without requiring a daemon request

#### Scenario: Connection recovers
- **WHEN** a later ping succeeds
- **THEN** the daemon version is retained, daemon aliases and instances are refreshed, and the appropriate controls become available

#### Scenario: Polling is bounded
- **WHEN** the app is running or shutting down
- **THEN** ping polling uses the declared interval and is cancelled during shutdown

### Requirement: Connectivity and alias-list contract coverage
The vendored OpenAPI contract SHALL include `GET /v1/ping` and `GET /v1/aliases`, and contract tests SHALL verify their routes and response schemas.

#### Scenario: Contract drift is detected
- **WHEN** either route or its response schema is missing or changed in the vendored contract
- **THEN** the contract test fails and identifies the drift
