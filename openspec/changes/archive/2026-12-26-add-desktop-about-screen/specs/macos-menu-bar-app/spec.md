# Spec Delta

## ADDED Requirements

### Requirement: Daemon ping contract
The vendored daemon contract SHALL include the existing `GET /v1/ping` operation and its `PingResponse` schema, including the required `status` and `version` fields.

#### Scenario: Ping route is vendored
- **WHEN** the vendored daemon contract is inspected
- **THEN** it defines `GET /v1/ping` with a `PingResponse` response schema

#### Scenario: Ping response schema is vendored
- **WHEN** the contract's `PingResponse` schema is parsed
- **THEN** it requires `status` with the value `ok` and a `version` string

### Requirement: About menu action
The application SHALL provide an **About…** menu action that opens a native macOS About screen.

#### Scenario: About screen opens from the menu
- **WHEN** the user selects **About…** from the application menu
- **THEN** a native About screen is presented

### Requirement: Desktop app version
The About screen SHALL display the desktop app's own version from its application bundle.

#### Scenario: Packaged app version is shown
- **WHEN** the About screen opens for a packaged desktop app with a bundle version
- **THEN** the screen displays that bundle version as the desktop app version

### Requirement: Development and release version display
Packaged app bundles SHALL carry the release tag version at an exact tag and `dev` otherwise, so the About screen does not display the template version placeholder.

#### Scenario: Untagged development build
- **WHEN** a development app is built or packaged without an exact tag
- **THEN** its desktop app version is `dev`

#### Scenario: Exact tag release
- **WHEN** a release app is packaged at an exact tag
- **THEN** its desktop app version is the tag without the leading `v`

### Requirement: Spinloop website link
The About screen SHALL provide a link to the Spinloop website at `https://spinloop.ai`.

#### Scenario: Website link is actionable
- **WHEN** the About screen is displayed
- **THEN** it presents an actionable link to the Spinloop website

### Requirement: Connected daemon version
When the configured daemon is connected and available, the About screen SHALL obtain its version from `GET /v1/ping` using the existing daemon connection and security policy and display the reported version. If the daemon is unavailable or the response has no usable version, the screen SHALL present the daemon version as unavailable without exposing credentials or transport details.

#### Scenario: Daemon version is shown
- **WHEN** the About screen opens and the configured daemon successfully returns a version from `/v1/ping`
- **THEN** the screen displays the reported daemon version

#### Scenario: Daemon is unavailable
- **WHEN** the configured daemon is not connected or the ping request fails
- **THEN** the screen marks the daemon version unavailable while continuing to display the desktop app version and website link

#### Scenario: Ping response has no version
- **WHEN** the daemon ping succeeds but its response contains no usable version
- **THEN** the screen marks the daemon version unavailable rather than inventing a value
