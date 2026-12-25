# engine-log-viewer Specification

## Purpose

Lets a desktop user inspect the captured output of any daemon engine instance in a native window, including instances that have already stopped or crashed, without leaving the app or reading daemon files directly.

## Requirements

### Requirement: Log action is available for every identified instance
The application SHALL provide an enabled **View Logs…** action for every engine instance with a non-empty `instanceId`, regardless of whether its state is running, stopped, or crashed. An instance without a usable ID SHALL NOT receive a log action.

#### Scenario: All instance states have log controls
- **WHEN** the menu contains running, stopped, and crashed instances with IDs
- **THEN** each instance has an enabled **View Logs…** action

#### Scenario: Missing identity has no log control
- **WHEN** an instance has no non-blank `instanceId`
- **THEN** no **View Logs…** action is offered for that instance

### Requirement: A native window shows the bounded log and can refresh it
Selecting **View Logs…** SHALL open a native macOS window for the selected instance and display the bounded content returned by `GET /v1/engines/{instanceId}/logs`. A manual **Refresh** action SHALL fetch and display a new current tail; the window SHALL NOT poll in the background.

#### Scenario: Stopped or crashed output opens in the window
- **WHEN** a user selects **View Logs…** for a stopped or crashed instance whose daemon response contains log content
- **THEN** a window titled for that instance opens and displays the returned content

#### Scenario: Refresh reads a new tail
- **WHEN** the user activates **Refresh** in the log window
- **THEN** another bounded log request is made and the window displays the new response without starting a polling task

### Requirement: Missing logs and failures are presented safely
When the daemon reports that no log exists, the window SHALL say so distinctly from an empty log. When a log request fails, the window SHALL show a sanitised diagnostic and SHALL NOT expose response bodies, credentials, credential-bearing URLs, or transport details. The application SHALL NOT read the daemon's log file directly.

#### Scenario: Missing log is not an empty successful log
- **WHEN** the daemon response has `missing: true`
- **THEN** the window reports that no log exists rather than presenting an empty log as a successful read

#### Scenario: Failure details are withheld
- **WHEN** the daemon returns an error containing a secret or the transport fails
- **THEN** the window shows only a generic sanitised diagnostic and no secret, response body, URL, or transport detail

### Requirement: Log requests preserve daemon security policy
Log requests SHALL use the configured daemon token provider and the same daemon URL preflight, HTTPS requirement for non-loopback plain HTTP, and redirect refusal as the other daemon operations. They SHALL NOT bypass authentication or read a local log path supplied by the daemon.

#### Scenario: Remote plain HTTP is refused before transport
- **WHEN** the configured daemon URL uses non-loopback plain HTTP
- **THEN** the log request is rejected before any network I/O

#### Scenario: Instance identity is escaped
- **WHEN** an instance ID contains characters that are not URL-safe
- **THEN** the log request uses the escaped instance ID in the instance-scoped logs path and retains the configured bearer authentication
