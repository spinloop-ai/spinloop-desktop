# Spec Delta

## Purpose

Provides a native macOS menu-bar experience for discovering Spinloop's machine-local configuration, observing local engine instances, and controlling them safely without changing the daemon implementation.

## ADDED Requirements

### Requirement: Menu-bar application bundle
The application SHALL be distributed as a macOS `.app` bundle with `LSUIElement` set to true, so it runs as a menu-bar extra without a Dock icon.

#### Scenario: Bundle inspection
- **WHEN** the application bundle is built and its `Info.plist` is inspected
- **THEN** the bundle contains `LSUIElement` with the value `true`

#### Scenario: Tagged release artifact
- **WHEN** a tagged release is published
- **THEN** CI builds the `.app` bundle and attaches a reproducible zip archive containing it to the GitHub release

### Requirement: Menu-bar template icon
The application SHALL use a Spinloop template icon that follows macOS Human Interface Guidelines for menu-bar extras, including template rendering, small-size legibility, and an accessible name.

#### Scenario: Icon presentation
- **WHEN** the menu bar renders the Spinloop icon in light and dark appearances
- **THEN** the icon uses template rendering rather than a fixed colour and remains legible at menu-bar size

### Requirement: Vendored daemon OpenAPI contract
The application SHALL use the daemon OpenAPI specification vendored at `macos/Contracts/openapi.yaml` as the contract source for app contract tests and CI. The contract SHALL describe the settled multi-engine instance routes and explicit stop targets, and the app SHALL NOT invent endpoints or add a compatibility layer for retired singular routes.

#### Scenario: Contract-aligned instance request
- **WHEN** the application requests engine instances, one instance's status, or that instance's metrics
- **THEN** it uses `/v1/engines`, `/v1/engines/{instanceId}`, or `/v1/engines/{instanceId}/metrics` as defined by the vendored specification

#### Scenario: Contract drift is visible
- **WHEN** the vendored contract no longer defines a route or payload used by the app
- **THEN** the parsed contract test fails and CI reports the drift

#### Scenario: Contract structure is validated
- **WHEN** the contract test reads the vendored YAML
- **THEN** it validates operations, request/response schema references, and flattened schema properties rather than searching for substrings

### Requirement: Running-engine statistics
The application SHALL display daemon engine state and available status and metrics statistics, including model or runner identity, uptime, and available engine and host figures.

#### Scenario: Running engine with optional statistics
- **WHEN** the daemon reports a running engine and supplies status and metrics
- **THEN** the menu-bar interface displays the available state, identity, uptime, and statistics

#### Scenario: Missing optional statistic
- **WHEN** a statistic is absent from a daemon response
- **THEN** the interface marks it unavailable rather than displaying zero

#### Scenario: Daemon request failure
- **WHEN** a status or metrics request fails or returns an authentication error
- **THEN** the interface reports the failure and marks previous data stale rather than presenting it as current

### Requirement: Alias-based controls
The application SHALL populate engine controls from aliases registered in the machine-local Spinloop configuration and SHALL NOT require a hard-coded alias list.

#### Scenario: Registered aliases
- **WHEN** the machine-local configuration contains registered aliases
- **THEN** the application offers controls for those aliases in stable order

#### Scenario: No registered aliases
- **WHEN** the machine-local configuration has no aliases
- **THEN** the application presents an empty-alias state and a way to resolve configuration instead of inventing controls

### Requirement: Explicit CLI discovery
The application SHALL support an explicitly configured Spinloop CLI path and known absolute CLI locations, and SHALL NOT depend solely on the `PATH` inherited by a GUI or launchd process. It SHALL invoke the CLI directly without sourcing a shell profile.

#### Scenario: Launchd without shell PATH
- **WHEN** the application is launched by launchd with no useful shell `PATH` and an explicit CLI path is configured
- **THEN** it locates and uses that CLI

#### Scenario: CLI cannot be found
- **WHEN** no configured or known CLI can be located
- **THEN** the application reports an actionable discovery error

#### Scenario: PATH fallback
- **WHEN** no explicit or known CLI is available and `PATH` contains directories
- **THEN** the application appends `spinloop` to each entry and accepts only a regular executable file, rejecting directories and non-executable files

### Requirement: Explicit configuration discovery
The application SHALL support an explicitly configured Spinloop configuration directory and honor `SPINLOOP_CONFIG_DIR`, `XDG_CONFIG_HOME`, and the home-directory fallback used by Spinloop's machine-local configuration.

#### Scenario: Launchd configuration override
- **WHEN** the application is launched by launchd without shell configuration variables and an explicit configuration directory is supplied
- **THEN** it reads the aliases from that directory

#### Scenario: Spinloop configuration precedence
- **WHEN** configuration discovery is performed with Spinloop's environment variables
- **THEN** it preserves the explicit app override, `SPINLOOP_CONFIG_DIR`, `XDG_CONFIG_HOME`, and home-directory resolution order

### Requirement: Safe engine starting
Start actions SHALL use the discovered CLI and an explicit machine-local alias, validate the alias with a CLI dry run, derive a complete deploy config, and send it to `POST /v1/start` on the configured daemon URL. They SHALL retain the returned `instanceId`, propagate resolution, process, HTTP, and exit failures, and SHALL NOT launch a foreground `serve --api` process or implicitly stop or replace another engine.

#### Scenario: Alias start reaches the daemon
- **WHEN** a user starts a registered alias
- **THEN** the application sends the resolved deploy config to the configured daemon's `/v1/start` endpoint and handles the returned `instanceId`

#### Scenario: Alias start fails closed
- **WHEN** alias resolution, CLI execution, process exit, or the daemon start request fails
- **THEN** the application reports the error and does not report a successful start

### Requirement: Credential-safe alias resolution
The application SHALL preserve supported credential semantics without silently dropping credentials or exposing secrets. It SHALL map supported literal engine API keys to `engineApiKey`, preserve key-file paths, and reject Hugging Face tokens or unsupported credential forms without sending a request or including secret values in errors.

#### Scenario: Engine API key
- **WHEN** a supported alias configuration contains a literal engine `api-key`
- **THEN** the start request carries that value in `engineApiKey` and does not duplicate it in `serveArgs`

#### Scenario: Hugging Face token
- **WHEN** an alias configuration for any supported runner contains `hf-token` or `hft`
- **THEN** resolution fails closed, no start request is sent, and neither `serveArgs` nor the error contains the token

#### Scenario: Thrown CLI failure
- **WHEN** the production CLI exits nonzero after writing arbitrary stdout or stderr
- **THEN** the UI error contains only generic exit or termination context, no raw output, and no start request is sent

#### Scenario: Layered daemon token
- **WHEN** `SPINLOOP_API_TOKEN` is supplied only by an adjacent `.env` or by Spinloop `ENV`
- **THEN** the dry run and daemon Authorization use the same layered token without persisting or logging it
- **AND** an authentication failure is propagated without exposing the token

### Requirement: Alias source fidelity
The application SHALL resolve preset paths and environment layers like Spinloop and render flags using each runner's own dialect. The dry run and deploy derivation SHALL use the same source and environment snapshot.

#### Scenario: Absolute and relative presets
- **WHEN** a Spinloop names an absolute preset or a relative preset
- **THEN** the absolute path is used unchanged and the relative path resolves beside the Spinloop source

#### Scenario: Environment precedence
- **WHEN** process environment, `.env`, and Spinloop `ENV` values differ
- **THEN** process values win over `.env`, `.env` fills gaps, Spinloop `ENV` overrides both, and the dry run receives those same values
- **AND** the explicit app configuration directory remains authoritative for `SPINLOOP_CONFIG_DIR` in both paths

#### Scenario: Malformed environment reference
- **WHEN** an `ENV` instruction or Spinloop scalar contains a malformed environment reference
- **THEN** resolution fails with only the instruction or location and no raw value or reference
- **AND** a malformed `ENV` instruction fails before CLI process execution

#### Scenario: Dotenv-derived validation failure
- **WHEN** an adjacent `.env` supplies a raw value that later fails field validation
- **THEN** the error identifies the field without exposing the raw value or any reference-like text

#### Scenario: Runner boolean values
- **WHEN** vLLM or MTPLX configuration contains a value such as `verbose=false`
- **THEN** the flag and value are rendered using that runner's dialect rather than llama.cpp's bare-boolean rules

#### Scenario: vLLM context reconciliation
- **WHEN** vLLM has `CONTEXT 32k` and its preset contains `max-model-len = 4096`
- **THEN** the request has `contextSize` 32000 and no raw `max-model-len` in `serveArgs`
- **AND** without an explicit `CONTEXT`, the preset's `max-model-len` supplies `contextSize` instead of llama.cpp's `ctx-size`

### Requirement: Safe engine stopping
The application SHALL never stop all engines by default and SHALL require a non-empty `instanceId` or an explicit user-confirmed `all:true` request for a stop operation.

#### Scenario: Stop without an identifier
- **WHEN** a user requests stop without an instance ID or explicit all-engine confirmation
- **THEN** the application does not send a stop request

#### Scenario: Instance stop
- **WHEN** a user requests stop for an identified running instance
- **THEN** the application sends a stop request containing that non-empty `instanceId`

#### Scenario: Explicit stop-all
- **WHEN** a user explicitly confirms an all-engine stop
- **THEN** the application sends `{ "all": true }` only after that confirmation

### Requirement: Stop controls remain available
The application SHALL provide instance stop and explicitly confirmed stop-all controls when the vendored multi-engine contract supports them; it SHALL NOT disable controls merely because a retired singular contract lacks instance identity.

#### Scenario: Multi-engine stop controls
- **WHEN** the active vendored contract defines instance stop and explicit stop-all
- **THEN** the application enables the appropriate controls and enforces the confirmation policy
