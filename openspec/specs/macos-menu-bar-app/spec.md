# macos-menu-bar-app Specification

## Purpose

Provides a native macOS menu-bar experience for discovering Spinloop's machine-local configuration, observing local engine instances, and controlling them safely without changing the daemon implementation.

## Requirements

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
Credentials SHALL follow one fail-closed policy across process, `.env`, `ENV`, preset, and `PARAM` layers. Credential spellings SHALL be canonicalised before validation and rendering. Supported engine API keys SHALL map to `engineApiKey`, key-file paths SHALL be preserved, and `SPINLOOP_API_TOKEN` SHALL be restricted to daemon Authorization. Preset-independent credential failures SHALL occur before preset fetching, CLI, or daemon I/O.

#### Scenario: Engine API key
- **WHEN** a supported alias configuration contains a literal engine `api-key` in a preset or `PARAM`
- **THEN** the start request carries that value in `engineApiKey` and does not duplicate it in `serveArgs`

#### Scenario: Normalized API-key spellings
- **WHEN** a preset or `PARAM` uses `api-key`, `api_key`, `apiKey`, or `apikey`
- **THEN** the spelling is canonicalised before policy validation and rendering, a supported key is carried only in `engineApiKey`, and no secret or raw API-key flag appears in `serveArgs`
- **AND** the same spellings in `.env` or `ENV` fail closed without a daemon request

#### Scenario: Daemon token reference outside Authorization
- **WHEN** `MODEL`, `PARAM`, `PRESET`, another deployment field, or a non-authorization `ENV` value references `SPINLOOP_API_TOKEN`, directly or through another variable
- **THEN** resolution fails before CLI, preset fetching, or daemon I/O and never places the token in deployment fields, URLs, arguments, errors, or logs

#### Scenario: Preset-independent credential preflight
- **WHEN** a Spinloop names a remote preset and has an invalid `PARAM` credential, including `hft` or a runner-unsupported API key
- **THEN** validation fails before any preset request, CLI execution, or daemon request

#### Scenario: Hugging Face token in any layer
- **WHEN** an alias configuration for any supported runner contains `HF_TOKEN`, `HUGGING_FACE_HUB_TOKEN`, `hf-token`, or `hft` in process environment, `.env`, `ENV`, a preset, or `PARAM`
- **THEN** resolution fails closed before CLI or daemon I/O, no start request is sent, and neither `serveArgs`, `StartRequest`, nor the error contains the token

#### Scenario: ENV hft
- **WHEN** a Spinloop contains `ENV hft=<secret>`
- **THEN** resolution fails closed without running the CLI and without exposing the value

#### Scenario: Dotenv HF token
- **WHEN** an adjacent `.env` contains `HF_TOKEN=<secret>`
- **THEN** resolution fails closed before preset fetching or daemon I/O and without exposing the value

#### Scenario: Unsupported environment engine credential
- **WHEN** `.env` or `ENV` supplies an engine credential such as `api-key`, `API_KEY`, or another credential-named variable other than `SPINLOOP_API_TOKEN`
- **THEN** resolution fails closed rather than silently dropping it or rendering it as an engine argument

#### Scenario: Thrown CLI failure
- **WHEN** the production CLI exits nonzero after writing arbitrary stdout or stderr
- **THEN** the UI error contains only generic exit or termination context, no raw output, and no start request is sent

#### Scenario: Layered daemon token
- **WHEN** `SPINLOOP_API_TOKEN` is supplied only by an adjacent `.env` or by Spinloop `ENV`
- **THEN** start, list, metrics, and stop requests use the same layered token without persisting or logging it
- **AND** an authentication failure is propagated as a generic HTTP status without exposing the token or response body

### Requirement: Layered daemon authentication for all operations
The application SHALL resolve daemon authentication at request time using the selected alias's resolved environment. Without a selected alias it SHALL use a single registered alias or require all registered aliases to agree on one token; differing tokens SHALL fail closed rather than selecting one arbitrarily. Tokens SHALL NOT be stored in `UserDefaults` or logs.

#### Scenario: Polling and stopping with dotenv token
- **WHEN** the process environment has no `SPINLOOP_API_TOKEN` and the selected or sole alias supplies it through `.env`
- **THEN** list, metrics, and stop requests carry its bearer token just like alias start

#### Scenario: Ambiguous alias tokens
- **WHEN** multiple aliases resolve to different daemon tokens and no alias is selected
- **THEN** the client fails with a non-sensitive ambiguity error and sends no unauthenticated request

#### Scenario: Invalid token-provider layers
- **WHEN** the token provider encounters `.env` `HF_TOKEN`, `ENV` `hft`, or another invalid credential layer
- **THEN** the same unified policy fails before list, metrics, or stop sends a daemon request

### Requirement: Alias source fidelity
Spinloop preset paths, environment layers, and runner dialects SHALL be preserved. Dry-run and derivation SHALL use identical preloaded source, preset, and environment content; the CLI SHALL receive the explicit resolved source path or URL. Registration and referenced content SHALL be rechecked after validation, with changes failing closed and no secret-bearing snapshot persisted.

#### Scenario: Absolute and relative presets
- **WHEN** a Spinloop names an absolute preset or a relative preset
- **THEN** the absolute path is used unchanged and the relative path resolves beside the Spinloop source

#### Scenario: Explicit source validation
- **WHEN** an alias is started
- **THEN** the CLI receives the resolved absolute local source path or explicit remote URL and derivation uses the content preloaded for that reference

#### Scenario: Source or preset changes during validation
- **WHEN** the registration, source, preset, or adjacent `.env` changes while the CLI dry run is running
- **THEN** no deployment request is sent and the user is asked to retry

#### Scenario: Relative alias working directory
- **WHEN** a hand-edited alias contains a relative source reference
- **THEN** it resolves against Spinloop's working-directory rule rather than being silently rebased onto the configuration directory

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
The application SHALL provide instance stop and explicitly confirmed stop-all controls when the vendored multi-engine contract supports them and a ping-verified daemon connection is active; it SHALL NOT disable controls merely because a retired singular contract lacks instance identity.

#### Scenario: Multi-engine stop controls
- **WHEN** the active vendored contract defines instance stop and explicit stop-all and ping succeeds
- **THEN** the application enables the appropriate controls and enforces the confirmation policy

#### Scenario: Disconnected stop controls
- **WHEN** ping fails or no connection has been established
- **THEN** **Stop All Engines…** is not shown and instance stop is disabled, with no stop request sent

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

### Requirement: Connected menu groups engine and alias controls
When a ping-verified daemon connection is active, the top-level menu SHALL contain an **Engines (N running)** submenu and an **Aliases** submenu. **Stop All Engines…** SHALL be in the engine submenu and **Reload Aliases** SHALL be in the alias submenu. While disconnected, these daemon submenus and their commands SHALL NOT be shown.

#### Scenario: Connected commands are grouped
- **WHEN** the daemon is connected and has aliases and engine instances
- **THEN** aliases and engines are in their respective submenus, with stop-all under Engines and reload under Aliases

#### Scenario: Disconnected submenus are hidden
- **WHEN** no successful ping establishes a daemon connection
- **THEN** neither daemon submenu nor its commands are shown, while local lifecycle, Settings, and Quit remain available

### Requirement: Engine submenu reports running count
The top-level engine submenu title SHALL report the number of engine instances whose daemon state is `running`; instances in other states SHALL NOT be counted.

#### Scenario: Running and stopped instances are counted differently
- **WHEN** the daemon reports two running instances and one stopped instance
- **THEN** the top-level title is **Engines (2 running)**

#### Scenario: No running instances are explicit
- **WHEN** the connected daemon has no running instances
- **THEN** the top-level title is **Engines (0 running)** and the submenu shows the empty or non-running engine state

### Requirement: Connection establishment precedes daemon data operations
Apart from the connection-establishment ping, the app SHALL NOT request aliases, instances, metrics, logs, or control operations until a successful authenticated ping. An expected initial disconnected state SHALL be presented as neutral connection status rather than an immediate error.

#### Scenario: Launch before a connection is established
- **WHEN** the app launches before a daemon connection is available
- **THEN** it does not request aliases, instances, metrics, logs, or controls and does not display an immediate connection error

#### Scenario: Connection recovery refreshes data
- **WHEN** a later ping succeeds
- **THEN** the app refreshes aliases and engine data and enables the connected submenus

### Requirement: Engine submenu presents inline metrics charts
For each engine, the submenu SHALL present available current gauges and retained-history sparklines for CPU, memory, GPU, speed, and prompt. Rows with neither current nor non-nil history data SHALL be omitted. Supplementary text SHALL appear only when available, without duplicating chart-backed resources. Partial gaps SHALL never become zero.

#### Scenario: Current values and retained history are shown
- **WHEN** metrics contain current figures, retained history, and a named GPU
- **THEN** the engine entry shows available gauges, sparklines, and supplementary values without a duplicate named-GPU text row

#### Scenario: Missing metrics do not become zero
- **WHEN** a chart row has no current value and no non-nil history samples, or a supplementary value is unavailable
- **THEN** the corresponding row is omitted rather than shown as zero or a dead unavailable row
- **AND** when only some values or samples are missing
- **THEN** the remaining values stay unavailable or gaps, never zero

#### Scenario: Stopped engine retains its history
- **WHEN** a stopped engine has no current resource figures but supplies retained history
- **THEN** history rows remain visible and rows without current or historical data are omitted

### Requirement: Percentage resource gauges use Spinloop thresholds
CPU, memory, and GPU resource gauges SHALL use green below 80%, yellow from 80% through 90%, and red above 90%, matching Spinloop dashboard and metrics gauges.

#### Scenario: Gauge below the warning threshold
- **WHEN** a percentage resource gauge has a current value below 80%
- **THEN** its filled portion is green

#### Scenario: Gauge warning boundary
- **WHEN** a percentage resource gauge has a current value of 80% or 90%
- **THEN** its filled portion is yellow

#### Scenario: Gauge above the critical threshold
- **WHEN** a percentage resource gauge has a current value above 90%
- **THEN** its filled portion is red

### Requirement: Resource sparkline points use Spinloop thresholds
Each available CPU, memory, or GPU resource sparkline sample SHALL be coloured from its own value: yellow from 80% through 90%, red above 90%, and the existing neutral chart colour below 80%. Missing samples SHALL remain gaps.

#### Scenario: Historical resource pressure keeps its colour
- **WHEN** a resource sparkline contains samples below 80%, from 80% through 90%, and above 90%
- **THEN** each sample uses its own neutral, yellow, or red colour regardless of position in the series

#### Scenario: Missing resource samples remain gaps
- **WHEN** a resource sparkline contains a missing sample between coloured samples
- **THEN** the missing sample is not drawn as zero or given a threshold colour

### Requirement: Non-utilisation trends remain neutral
Generation-speed and prompt-progress chart elements SHALL retain their existing neutral colour rather than using utilisation threshold colours.

#### Scenario: Speed and prompt values exceed utilisation thresholds
- **WHEN** a speed or prompt chart contains values above 90% of its drawing scale
- **THEN** its gauge and sparkline remain neutral instead of becoming yellow or red

### Requirement: Stable menu during daemon polling
The application SHALL continue polling the daemon. An unchanged poll SHALL NOT rebuild menu items or submenus. While any menu is open, changed values in existing engine statistic items SHALL update in place without replacing those items or their submenu. Structural or other presentation changes SHALL be deferred until all open menus close, then rendered from the latest state.

#### Scenario: Unchanged poll preserves menu identity
- **WHEN** a successful poll returns the same aliases, instances, metrics, connection state, and visible messages as the previous render
- **THEN** the existing menu item and submenu instances are retained and no redundant menu reconstruction occurs

#### Scenario: Changed metrics do not close an open submenu
- **WHEN** new metrics arrive while an engine or alias submenu is open
- **THEN** the existing menu, submenu, item, and chart view instances are retained and their visible values update without waiting for the menu to close

#### Scenario: Closed menu renders changed state
- **WHEN** daemon data changes while no menu is open
- **THEN** the menu is rebuilt once with the latest state

### Requirement: Nested submenu lifecycle preserves stable polling
The application SHALL keep the redraw guard active while any top-level menu or submenu remains open and SHALL defer structural changes until all open menus close.

#### Scenario: Engines submenu closes before top-level menu
- **WHEN** the Engines submenu closes while the top-level menu remains open and new metrics arrive
- **THEN** the existing instances are retained and live values continue updating until the top-level menu closes

#### Scenario: Structural changes wait until all menus close
- **WHEN** engine rows, aliases, connection state, or other menu structure change while a menu or submenu is open
- **THEN** the existing structure remains intact and the latest structural presentation is applied after all open menus close

### Requirement: Chart panels preserve native menu material
Chart views SHALL NOT paint an opaque background over the menu’s native material, and their labels, gauges, and sparklines SHALL remain visible.

#### Scenario: Native glass remains visible behind charts
- **WHEN** a chart view draws within a menu with translucent native material
- **THEN** untouched pixels remain transparent so the native material shows through while the chart content remains visible

### Requirement: Native windows activate and come forward
When the user opens Settings, Logs, or another native window from the menu, the application SHALL activate itself and order the requested window in front and make it key, even when another application or window was active. Reopening an existing window SHALL bring that same window forward rather than create a duplicate.

#### Scenario: Accessory app is not active
- **WHEN** the menu-bar accessory application is not the active application
- **THEN** it is activated before the requested window is ordered front and made key

#### Scenario: Existing window is reopened
- **WHEN** Settings or Logs is opened again while its window already exists
- **THEN** the same window is activated, ordered front, and made key without a duplicate window being created
