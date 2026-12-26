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
The **Stop Spinloop** menu action SHALL require explicit confirmation and SHALL terminate only the daemon child process launched by **Start Spinloop**, waiting for it to exit. Application shutdown SHALL also terminate only that app-owned child without sending the engine stop-all API. It SHALL NOT stop an unrelated daemon or substitute the engine stop-all API.

#### Scenario: Confirmed app-owned stop
- **WHEN** the user confirms **Stop Spinloop** for the app-owned daemon
- **THEN** the app terminates that child process and waits for its exit

#### Scenario: Unconfirmed or unowned stop sends no signal
- **WHEN** the user cancels confirmation or no app-owned daemon child exists
- **THEN** no process signal or engine stop-all request is sent

#### Scenario: App quit stops only the owned child
- **WHEN** the desktop app quits while its daemon child is running
- **THEN** the app terminates that child without sending an engine stop-all request

### Requirement: Settings window owns connection paths
The app SHALL provide a native **Settings…** window containing non-credential fields for the Spinloop CLI path, configuration directory, UDS socket path, and HTTP(S) daemon URL. Saving SHALL apply the selected connection and configuration without persisting tokens or other credentials; the standalone config-directory panel SHALL no longer be offered.

#### Scenario: Native settings fields
- **WHEN** the user opens **Settings…**
- **THEN** a native window presents CLI, configuration directory, socket path, and daemon URL fields

#### Scenario: Settings save applies connection
- **WHEN** the user saves valid non-credential settings
- **THEN** the app applies the selected transport and configuration without storing a token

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
