# Spec Delta

## ADDED Requirements

### Requirement: Alias list comes from the daemon
The app SHALL obtain menu aliases from `GET /v1/aliases` on the configured daemon and SHALL NOT read a local `config.json` alias registry or derive aliases from local Spinloop files.

#### Scenario: Daemon aliases are displayed
- **WHEN** the daemon returns an alias list
- **THEN** the menu uses the daemon's returned entries and order rather than any local registry

#### Scenario: Missing aliases remain unavailable
- **WHEN** a daemon alias entry has `status: "missing"`
- **THEN** it is presented as unavailable and cannot be started, with no local fallback alias substituted

#### Scenario: Empty daemon registry
- **WHEN** the connected daemon returns an empty alias array
- **THEN** the app shows the connected empty-alias state and does not read local aliases

#### Scenario: Alias list failure is safe
- **WHEN** the daemon alias-list request fails or returns invalid data
- **THEN** the app shows only a sanitised error and does not fall back to local `config.json` parsing
