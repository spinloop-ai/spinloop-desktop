# daemon-alias-api Specification

## Purpose

Lets the macOS app request daemon-local alias metadata and start an alias without duplicating Spinloop parsing, deployment derivation, or engine credential handling.

## Requirements

### Requirement: The selected daemon resolves the alias
The app SHALL send the selected alias name to the configured daemon and SHALL NOT resolve the alias through a local Spinloop source, CLI subprocess, or locally derived deploy config.

#### Scenario: Alias start uses daemon-local configuration
- **WHEN** the user starts a registered alias
- **THEN** the app requests that alias from the configured daemon and the daemon uses its own registry, sources, environment, and presets

#### Scenario: Alias references are not exported
- **WHEN** an alias has a local path or remote source reference
- **THEN** the app sends only the alias name and never sends the reference, source contents, environment, or derived deployment to the daemon

### Requirement: Alias start is empty and instance-scoped
`POST /v1/aliases/{alias}/start` SHALL be called with no body or an empty JSON object, and the app SHALL require a non-empty `instanceId` in the returned start response.

#### Scenario: Successful alias start
- **WHEN** the daemon returns an alias-start response containing an instance ID
- **THEN** the app records that instance ID and refreshes the instance list

#### Scenario: Missing instance identity
- **WHEN** the daemon returns a successful alias-start response without a non-empty instance ID
- **THEN** the app reports an invalid response and does not present a started instance

### Requirement: Alias metadata and failures are safe
The app SHALL decode only the daemon's allow-listed alias metadata and start fields, and SHALL withhold daemon error bodies, transport diagnostics, URLs, and response details that could contain credentials.

#### Scenario: Metadata is displayed without secrets
- **WHEN** the daemon returns alias metadata containing provider, model, served name, context, and source kind
- **THEN** the app can use those non-secret fields without receiving credentials, raw configuration, serve arguments, or credential-bearing URLs

#### Scenario: Daemon error echoes a secret
- **WHEN** the daemon returns a non-2xx response whose body contains a credential
- **THEN** the app shows only a sanitised HTTP status error and never includes the body or credential in the menu error

### Requirement: Every daemon operation is preflighted
The shared app client SHALL require HTTPS for every non-loopback daemon endpoint and SHALL permit plain HTTP only for a loopback endpoint. It SHALL perform this check before token resolution or network I/O for alias metadata/start, explicit start, instance list/status/metrics, and stop operations. It SHALL refuse redirect following so credentials or request bodies cannot be forwarded to an unchecked destination, and SHALL require daemon authentication when the daemon demands it.

#### Scenario: Remote plain HTTP is refused for every operation
- **WHEN** the configured daemon URL is non-loopback plain HTTP
- **THEN** the app rejects every daemon operation before token resolution or transport and does not send a bearer token

#### Scenario: A redirect is not followed
- **WHEN** an allowed daemon endpoint returns a redirect
- **THEN** the app surfaces a sanitised error without following the redirect or forwarding credentials

#### Scenario: Remote HTTP URL warns the user
- **WHEN** the configured daemon URL is non-loopback plain HTTP
- **THEN** the menu presents an actionable HTTPS warning and no request or token resolution occurs

#### Scenario: Remote HTTPS is used
- **WHEN** the configured daemon URL is non-loopback HTTPS and the caller supplies the daemon token through the token provider
- **THEN** the app sends the alias request with bearer authentication and without putting the token in the URL or request body

### Requirement: Existing instance controls remain explicit
The app SHALL continue to use the instance list, per-instance status and metrics, and explicit instance stop or confirmed stop-all requests; alias start SHALL NOT replace or stop another instance.

#### Scenario: Alias start coexists with an existing instance
- **WHEN** an alias start succeeds while another instance is running
- **THEN** the app refreshes both instances and leaves their explicit stop controls independent

#### Scenario: Stop policy is unchanged
- **WHEN** a stop request has no instance ID or lacks explicit stop-all confirmation
- **THEN** the app sends no stop request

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
