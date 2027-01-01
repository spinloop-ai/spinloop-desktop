# desktop-daemon Specification

## Purpose

Lets a macOS desktop user run a local Spinloop daemon over a private Unix domain socket, manage only the daemon process owned by the app, and keep connection paths in a native settings window.

## Requirements

### Requirement: UDS is the default daemon transport
The app SHALL use the configured UDS socket by default, deriving its default path as `daemon/spinloop.sock` beneath the resolved Spinloop configuration directory. An explicitly configured HTTP(S) daemon URL SHALL select the existing HTTP transport instead; UDS SHALL NOT silently fall back to TCP.

#### Scenario: Default socket path
- **WHEN** no HTTP URL or socket override is configured
- **THEN** daemon requests use `<resolved-config-dir>/daemon/spinloop.sock`

#### Scenario: Explicit HTTP override
- **WHEN** Settings contains a valid HTTP(S) daemon URL
- **THEN** daemon requests use that URL instead of the default socket

#### Scenario: No TCP fallback
- **WHEN** the selected UDS socket cannot be used
- **THEN** the request fails and is not retried over TCP

### Requirement: UDS transport preserves daemon security
The app SHALL verify that the selected socket and its parent directory are owner-only before connecting or sending credentials, and SHALL preserve bearer authentication, redirect refusal, bounded responses, and sanitised failures for every daemon operation.

#### Scenario: Unsafe socket is refused
- **WHEN** the socket or its parent directory is not owner-only
- **THEN** no connection or credential transmission occurs

#### Scenario: Authentication and redirect policy remain intact
- **WHEN** a daemon operation uses UDS with a configured bearer token
- **THEN** the token is sent only in Authorization and redirects are not followed

### Requirement: Start Spinloop launches an app-owned daemon
The **Start Spinloop** menu action SHALL launch the configured Spinloop CLI as `daemon --api-socket <socket-path>` with the resolved configuration directory, wait for the UDS endpoint to become ready, and report only sanitised startup failures. It SHALL NOT adopt or signal an existing daemon it did not launch.

#### Scenario: Successful daemon start
- **WHEN** the user selects **Start Spinloop** with a valid CLI and socket configuration
- **THEN** the app launches the daemon with UDS and begins using that socket when it is ready

#### Scenario: Startup failure is not reported as success
- **WHEN** the CLI cannot launch or the socket does not become ready
- **THEN** the app reports a sanitised failure and does not claim the daemon started

#### Scenario: Existing daemon is not adopted
- **WHEN** a socket is already in use but was not launched by this app
- **THEN** the app does not take ownership of or signal that daemon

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

### Requirement: Settings displays defaults for unset fields
The Settings window SHALL show the effective default for an unset non-credential connection field as placeholder text without changing the field's value or persisting it as an explicit override.

#### Scenario: Resolved path defaults
- **WHEN** no explicit app value is set for the configuration directory or socket path
- **THEN** the fields show the resolved configuration directory and derived `<resolved-config-dir>/daemon/spinloop.sock` as placeholders, while their actual values remain empty

#### Scenario: CLI and daemon URL defaults
- **WHEN** no explicit CLI path or daemon URL is set
- **THEN** the CLI field shows the discovered executable path when available and the daemon URL field shows the UDS default without inventing a TCP URL
- **AND** no placeholder value is invented when CLI discovery finds no executable

#### Scenario: Saving untouched fields preserves discovery
- **WHEN** the user saves without editing an unset field
- **THEN** the displayed default is not persisted and existing environment, discovery, and home-directory fallback behaviour remains in effect

#### Scenario: Explicit edit replaces placeholder
- **WHEN** the user enters a non-credential setting
- **THEN** the entered value replaces the placeholder and is validated and saved using the existing rules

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

### Requirement: Transient app-owned daemon startup failures are retried
The app SHALL retry transient daemon launch and readiness failures with exponential backoff, bounding all startup attempts and backoff delays to 30 seconds in total. Invalid configuration, duplicate starts, cancellation, and socket-path conflicts SHALL NOT be retried.

#### Scenario: Transient failure recovers
- **WHEN** an app-owned daemon launch or readiness attempt fails and a later attempt succeeds within the 30-second window
- **THEN** the app marks only the successful app-owned daemon as running and begins using its UDS endpoint

#### Scenario: Backoff is exponential and bounded
- **WHEN** a transient startup attempt fails while time remains in the retry window
- **THEN** the next attempt waits for an exponentially increasing delay and the combined attempt and delay time does not exceed 30 seconds

#### Scenario: Retry window is exhausted
- **WHEN** no startup attempt succeeds before the 30-second retry window expires
- **THEN** the app stops retrying, clears the failed app-owned attempt, returns to idle, and reports a sanitised startup failure

#### Scenario: Non-retryable conditions fail immediately
- **WHEN** the CLI is missing, the socket already exists before startup, another start is already active, or startup is cancelled
- **THEN** the app preserves the existing error or cancellation behaviour and makes no further launch attempt

#### Scenario: Failed attempts preserve process ownership
- **WHEN** an attempt that launched an app-owned child fails before readiness
- **THEN** the app terminates only that child and clears its ownership before any retry, without adopting or signalling an existing daemon

#### Scenario: A remaining socket path is not automatically healed
- **WHEN** a failed attempt leaves the configured socket path present
- **THEN** the app does not remove the path or launch a replacement and reports a sanitised startup failure

### Requirement: Running-engine shutdown confirmation
When a ping-verified daemon reports at least one running engine, choosing **Quit Spinloop Desktop** SHALL present a confirmation before application termination. Cancelling SHALL NOT terminate the app, stop polling, or signal a process. Quitting with no running engines SHALL NOT require this additional confirmation. **Stop Spinloop** SHALL retain its existing explicit confirmation. Confirmed shutdown SHALL preserve app-owned process ownership and SHALL NOT issue an engine stop-all request.

#### Scenario: Cancel Quit with running engines
- **WHEN** the user chooses **Quit Spinloop Desktop** while the connected daemon reports running engines and cancels the confirmation
- **THEN** the app and its polling continue and no process is signaled

#### Scenario: Confirm Quit with running engines
- **WHEN** the user confirms **Quit Spinloop Desktop** while engines are running
- **THEN** the existing application termination and app-owned child cleanup runs
- **AND** no engine stop-all request is issued and no existing or remote daemon is signaled

#### Scenario: Quit without running engines
- **WHEN** the user chooses **Quit Spinloop Desktop** and the connected daemon reports no running engines
- **THEN** no additional running-engine confirmation is shown and termination proceeds

#### Scenario: Stop Spinloop with running engines
- **WHEN** the user chooses **Stop Spinloop** while engines are running
- **THEN** the existing confirmation is shown and cancelling it sends no process signal
