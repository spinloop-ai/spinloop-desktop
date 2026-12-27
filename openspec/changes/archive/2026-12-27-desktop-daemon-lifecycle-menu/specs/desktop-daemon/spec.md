# Spec Delta

## ADDED Requirements

### Requirement: Explicit daemon URL takes precedence over local lifecycle
When Settings or the environment selects an explicit HTTP(S) daemon URL, the app SHALL use that endpoint and SHALL NOT launch, adopt, or stop a local daemon for that configuration.

#### Scenario: Remote daemon is configured
- **WHEN** Settings contains an HTTP(S) daemon URL
- **THEN** the app uses that URL for daemon requests and does not launch a local daemon

#### Scenario: Loopback HTTP is explicitly configured
- **WHEN** Settings contains an explicit loopback HTTP daemon URL
- **THEN** the app uses that URL rather than replacing it with the default UDS lifecycle

### Requirement: Default UDS launch connects or starts only when needed
With the default UDS configuration, application launch SHALL use an existing responsive socket read-only without taking ownership, and SHALL launch an app-owned daemon only when no socket exists. An existing but unavailable socket SHALL NOT be removed or replaced automatically.

#### Scenario: Existing daemon is reused without ownership
- **WHEN** the default UDS socket already exists and responds
- **THEN** the app connects to it read-only and does not launch or signal a child process

#### Scenario: No socket requires an owned start
- **WHEN** the default UDS socket does not exist
- **THEN** the app launches its own daemon, waits for readiness, and then uses that socket

#### Scenario: Existing socket is not automatically healed
- **WHEN** a socket exists but the daemon is unavailable
- **THEN** the app does not remove the socket or launch a replacement daemon automatically

### Requirement: Local lifecycle controls are disabled for explicit URLs
When an explicit HTTP(S) daemon URL is selected, **Start Spinloop** and **Stop Spinloop** SHALL be disabled and SHALL NOT signal a local or remote daemon; **Settings** SHALL remain available to select a local UDS connection.

#### Scenario: Explicit URL disables local process actions
- **WHEN** an explicit HTTP(S) daemon URL is selected
- **THEN** both local lifecycle actions are disabled and no process signal is sent

## MODIFIED Requirements

### Requirement: Stop Spinloop stops only the app-owned daemon
The **Stop Spinloop** menu action SHALL require explicit confirmation and SHALL terminate only the daemon child process launched by the app, waiting for its exit. Application shutdown SHALL also terminate only that app-launched child without sending the engine stop-all API. It SHALL NOT stop an unrelated, existing, or remote daemon or substitute the engine stop-all API.

#### Scenario: Confirmed app-owned stop
- **WHEN** the user confirms **Stop Spinloop** for the app-launched daemon
- **THEN** the app terminates that child process and waits for its exit

#### Scenario: Unconfirmed or unowned stop sends no signal
- **WHEN** the user cancels confirmation or no app-owned daemon child exists
- **THEN** no process signal or engine stop-all request is sent

#### Scenario: App quit stops only the owned child
- **WHEN** the desktop app quits while its daemon child is running
- **THEN** the app terminates that child without sending an engine stop-all request

#### Scenario: Remote or existing daemon is never stopped by app shutdown
- **WHEN** the app quits while using an explicit URL or a read-only existing daemon
- **THEN** no process signal or engine stop-all request is sent
