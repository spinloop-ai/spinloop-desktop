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
The **Engines** submenu SHALL present machine-level CPU, memory, and GPU charts once, at the top above the per-engine sections, with machine history merging every reported engine's retained history by timestamp so each timestamp appears once. Each per-engine section SHALL present only that engine's speed and prompt charts alongside its identity, uptime, and supplementary text. Rows with neither current nor non-nil history SHALL be omitted, and partial gaps SHALL never become zero.

#### Scenario: Machine charts appear once above the engine sections
- **WHEN** the connected daemon reports two running engines
- **THEN** the **Engines** submenu shows CPU, memory, and GPU machine charts once at the top
- **AND** each engine's section shows only its own speed and prompt charts, identity, uptime, and supplementary text

#### Scenario: Machine history merges engine histories by timestamp
- **WHEN** two engines report retained histories with overlapping and distinct timestamps
- **THEN** the machine sparklines show each timestamp once, spanning the union of both engines' windows
- **AND** a stopped engine's retained history continues to contribute machine samples

#### Scenario: Current values and retained history are shown
- **WHEN** metrics contain current figures, retained history, and a named GPU
- **THEN** the machine section shows the available gauges and sparklines and the engine sections show their supplementary values without a duplicate named-GPU text row

#### Scenario: No machine data omits the machine section
- **WHEN** no reported engine supplies machine figures or retained history
- **THEN** the **Engines** submenu shows no machine section

#### Scenario: Missing metrics do not become zero
- **WHEN** a chart row has no current value and no non-nil history samples, or a supplementary value is unavailable
- **THEN** the corresponding row is omitted rather than shown as zero or a dead unavailable row
- **AND** when only some values or samples are missing
- **THEN** the remaining values stay unavailable or gaps, never zero

#### Scenario: Stopped engine retains its history
- **WHEN** a stopped engine has no current resource figures but supplies retained history
- **THEN** its speed and prompt history rows remain visible and the machine charts include its retained samples
- **AND** rows without current or historical data are omitted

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
The application SHALL continue polling the daemon. An unchanged poll SHALL NOT rebuild menu items or submenus. While any application or status menu is open, changed values in existing engine statistic items SHALL update in place without replacing those items or their submenu. Structural or other presentation changes SHALL be deferred until all open menus close, then rendered from the latest state. Daemon-version-only and alias-reference-only changes SHALL NOT rebuild menu identities.

#### Scenario: Unchanged poll preserves menu identity
- **WHEN** a successful poll returns the same aliases, instances, metrics, connection state, and visible messages as the previous render
- **THEN** the existing menu item and submenu instances are retained and no redundant menu reconstruction occurs

#### Scenario: Changed metrics do not close an open submenu
- **WHEN** new metrics arrive while an engine or alias submenu is open
- **THEN** the existing menu, submenu, item, and chart view instances are retained and their visible values and accessibility summaries update without waiting for the menu to close

#### Scenario: Closed menu renders changed state
- **WHEN** daemon data changes while no menu is open
- **THEN** the menu is rebuilt once with the latest state

#### Scenario: Version-only poll preserves identity and announces generically
- **WHEN** only the daemon version changes between polls
- **THEN** existing menu items and submenus are retained and a generic daemon-version announcement is delivered without exposing the version string

#### Scenario: Alias reference-only change is presentation-invisible
- **WHEN** only an alias's non-rendered reference changes between polls
- **THEN** existing alias menu items and submenus are retained and no announcement is delivered

### Requirement: Nested submenu lifecycle preserves stable polling
The application SHALL keep the redraw guard active while any top-level application menu, status menu, or submenu remains open and SHALL defer structural changes until all open menus close. Accessibility announcement delivery SHALL use the same complete hierarchy guard.

#### Scenario: Engines submenu closes before top-level menu
- **WHEN** the Engines submenu closes while the top-level menu remains open and new metrics arrive
- **THEN** the existing instances are retained and live values continue updating until the top-level menu closes

#### Scenario: Structural changes wait until all menus close
- **WHEN** engine rows, aliases, connection state, or other menu structure change while a menu or submenu is open
- **THEN** the existing structure remains intact and the latest structural presentation is applied after all open menus close

#### Scenario: Application and status hierarchies share announcement guard
- **WHEN** status changes while either NSApp.mainMenu or the status menu hierarchy is open
- **THEN** announcement delivery waits until the entire relevant hierarchy has closed and uses only the current rendered snapshot

### Requirement: Chart panels preserve native menu material
Chart views SHALL NOT paint an opaque background over the menu’s native material, and their labels, gauges, and sparklines SHALL remain visible.

#### Scenario: Native glass remains visible behind charts
- **WHEN** a chart view draws within a menu with translucent native material
- **THEN** untouched pixels remain transparent so the native material shows through while the chart content remains visible

### Requirement: Native windows activate and come forward
When the user opens Settings, Logs, Metrics, or another native window from the menu, the application SHALL activate itself and order the requested window in front and make it key, even when another application or window was active. Reopening an existing window SHALL bring that same window forward rather than create a duplicate.

#### Scenario: Accessory app is not active
- **WHEN** the menu-bar accessory application is not the active application
- **THEN** it is activated before the requested window is ordered front and made key

#### Scenario: Existing window is reopened
- **WHEN** Settings, Logs, or Metrics is opened again while its window already exists
- **THEN** the same window is activated, ordered front, and made key without a duplicate window being created

### Requirement: Settings connection groups
The Settings window SHALL group the Spinloop CLI path and configuration directory separately from the Unix socket path and daemon URL using clear native section labels.

#### Scenario: Related settings are grouped
- **WHEN** the Settings window is displayed
- **THEN** the CLI path and configuration directory appear in one labelled section and the socket path and daemon URL appear in another

#### Scenario: Existing settings remain available
- **WHEN** the Settings window is displayed
- **THEN** all four existing setting fields and their default placeholders remain available without adding credential fields

### Requirement: Settings layout and actions
The Settings window SHALL align labels with their fields and use consistent macOS margins, row spacing, section separation, and standard Cancel and Save button presentation.

#### Scenario: Settings use a consistent grid
- **WHEN** the Settings window is displayed
- **THEN** each label is aligned with its field and related rows and sections have consistent visual spacing

#### Scenario: Settings actions use native conventions
- **WHEN** the Settings window is displayed
- **THEN** Cancel and Save are presented as standard macOS buttons with Save as the default action and Cancel available as the escape action

### Requirement: Native settings toolbar and panes
The Settings window SHALL use a visible, noncustomizable native toolbar with one native segmented control containing full Spinloop and Daemon Connection labels, native active-item feedback, pane-specific window titles, and app-session restoration of the most recently viewed pane.

#### Scenario: Toolbar destinations switch content
- **WHEN** the user selects Spinloop or Daemon Connection in the toolbar
- **THEN** the corresponding fields are shown and the selected destination receives native active-item feedback in the single segmented control with both full labels visible

#### Scenario: All settings remain available
- **WHEN** either destination is selected
- **THEN** all four existing fields remain accessible across the two panes and Save and Cancel remain available

#### Scenario: Window title identifies the pane
- **WHEN** the user switches between Settings destinations
- **THEN** the window title identifies the visible pane

#### Scenario: Last pane is restored within the app session
- **WHEN** Settings is closed and reopened without relaunching the app
- **THEN** the most recently viewed pane is restored

#### Scenario: Relaunch does not persist UI destination
- **WHEN** the app process is relaunched
- **THEN** Settings opens with the initial Spinloop pane and no toolbar destination is persisted as a connection preference

#### Scenario: Focus and navigation order exclude hidden panes
- **WHEN** the user changes destinations or reopens Settings
- **THEN** focus and accessibility navigation order include only controls in the visible pane, falling back to that pane's first field when the remembered field is hidden

### Requirement: Settings drafts survive window re-presentation
Re-presenting an already visible Settings window SHALL preserve unsaved field edits, validation context, selected pane, and focus. Closing or cancelling Settings SHALL discard unsaved edits before a later reopening.

#### Scenario: Visible window is brought forward again
- **WHEN** the user invokes Settings while its window is already visible with unsaved edits
- **THEN** the same window comes forward without resetting fields, errors, pane selection, or focus

#### Scenario: Closed window reopens from persisted values
- **WHEN** the user cancels or closes Settings and later reopens it
- **THEN** unsaved edits and previous validation messages are cleared and fields are populated from persisted values and defaults

### Requirement: Settings validation reveals the offending field
When Settings validation fails, the application SHALL show a sanitised error and reveal and focus the field that requires correction, including when that field is in the nonselected pane.

#### Scenario: Invalid field is in the other pane
- **WHEN** Save fails because a field in the nonselected pane is invalid
- **THEN** the application selects that field's pane, moves focus to the field, and presents the sanitised validation error

### Requirement: Settings controls have accessible relationships
Settings fields SHALL expose their visible labels to assistive technology, toolbar destinations SHALL expose their selected state, and pane and validation changes SHALL be announced without unexpected focus changes.

#### Scenario: Labels and selection are available to assistive technology
- **WHEN** assistive technology focuses a Settings field or toolbar destination
- **THEN** it receives the control's accessible label and, for a destination, its selected state

#### Scenario: Pane and error changes are announced
- **WHEN** the visible pane or validation message changes
- **THEN** assistive technology receives the change and focus moves only when needed to correct an invalid field or follow the user's navigation action

### Requirement: Native application menu commands
While retaining its menu-bar-extra presentation, the application SHALL provide native App, Edit, View, and Window menus with About, Settings on Command–Comma, Quit, standard text editing and window commands, and menu equivalents for both Settings toolbar destinations.

#### Scenario: Settings keyboard command
- **WHEN** the user presses Command–Comma
- **THEN** Settings opens or the existing Settings window comes forward without creating a duplicate

#### Scenario: Standard editing commands
- **WHEN** the user invokes Cut, Copy, Paste, or Select All from the Edit menu while editing a native field
- **THEN** the command applies to the active field using standard macOS behavior

#### Scenario: Standard window commands
- **WHEN** the user invokes Close or Bring All to Front from the Window menu
- **THEN** the command applies to the app's native windows using standard macOS behavior

#### Scenario: Toolbar destinations have menu equivalents
- **WHEN** the user chooses either Settings destination from the View menu
- **THEN** the corresponding Settings pane is selected with the same behavior as its toolbar command

### Requirement: Application accessibility names roles and values
The status item, menu commands, metric charts, and native window controls SHALL expose accessible names, roles, values, and relationships. Metric charts SHALL include available current, range, trend, and gap information rather than only a visual drawing.

#### Scenario: Status item and menus are identifiable
- **WHEN** assistive technology focuses the status item or a menu command
- **THEN** it receives the control's accessible name, role, enabled state, and available keyboard equivalent

#### Scenario: Chart meaning is available without vision
- **WHEN** assistive technology focuses a metric chart
- **THEN** it receives the current value and available range, trend, and missing-sample information without converting missing values to zero

#### Scenario: Trend describes the latest valid movement
- **WHEN** metric history is non-monotonic or ends with missing samples
- **THEN** the chart summary describes direction between the latest two valid samples and reports the missing-sample count

### Requirement: Application keyboard and focus behavior
All native window and menu actions SHALL be reachable and operable with a keyboard alone, with logical focus order, visible focus, and no keyboard trap. Custom controls SHALL preserve standard editing, selection, and activation behavior.

#### Scenario: Keyboard user completes native window tasks
- **WHEN** a keyboard-only user navigates Settings, About, Logs, and Metrics
- **THEN** every required field, destination, button, link, and log action is reachable and operable in a logical order

#### Scenario: Focus remains predictable
- **WHEN** a pane, window, or asynchronous status changes
- **THEN** focus follows the user's action or validation requirement and is never trapped or moved solely because of a background update

#### Scenario: Website activation is scoped to link focus
- **WHEN** About metadata has focus and the user presses Space
- **THEN** the website does not open, and standard activation opens it exactly once only when the link itself is focused

### Requirement: Application accessibility change announcements
Asynchronous connection, daemon version, metrics, log, and validation changes SHALL expose sanitised status updates to assistive technology without sensitive details or unexpected focus changes.

#### Scenario: Asynchronous status is announced safely
- **WHEN** daemon version, metrics, or log status changes
- **THEN** assistive technology receives the current sanitised status without credentials, response bodies, or transport details

#### Scenario: Unchanged polling is quiet
- **WHEN** a background poll produces no user-visible change
- **THEN** no repeated announcement or focus change occurs

#### Scenario: Daemon-controlled identifiers are excluded
- **WHEN** a daemon version or instance ID contains sensitive or malformed text
- **THEN** announcements use generic status messages and exclude that text

#### Scenario: Uptime alone is not a metrics update
- **WHEN** only an engine's uptime changes between polls
- **THEN** no metrics announcement occurs

#### Scenario: Disconnect does not announce stale engine state as current
- **WHEN** a stale metrics response is followed by a ping failure
- **THEN** the announcement reports disconnection without saying metrics are current, reporting a zero-engine update, or announcing an engine metrics update

#### Scenario: Menu snapshot delivery waits for active app and closed menu hierarchy
- **WHEN** menu snapshot status changes while the app is inactive or any main or status menu is open
- **THEN** delivery waits until the app is active and the entire menu hierarchy has closed, uses only the current rendered snapshot, and advances bookkeeping only after successful delivery

### Requirement: About information hierarchy
The About screen SHALL present Spinloop Desktop as the primary title with desktop version, daemon version, and website information in a secondary metadata hierarchy using native macOS typography and spacing.

#### Scenario: About metadata has a clear hierarchy
- **WHEN** the About screen is displayed
- **THEN** the application title is visually primary and the version and website rows are aligned beneath it with consistent spacing

#### Scenario: About retains its information and actions
- **WHEN** the About screen is displayed
- **THEN** the desktop version, daemon version or unavailable state, and actionable Spinloop website link remain visible

### Requirement: About website link presentation
The About screen SHALL present the Spinloop website as a native macOS link rather than a generic rounded button, with an accessible destination and keyboard activation.

#### Scenario: Website uses link styling
- **WHEN** the About screen is displayed
- **THEN** the website control uses link styling and remains actionable through the existing website URL

#### Scenario: Website exposes link semantics
- **WHEN** assistive technology or the keyboard activates the website control
- **THEN** it is exposed as a link to the Spinloop website and opens the same destination as pointer activation

### Requirement: About remains available for invalid configuration
The About screen SHALL open even when the daemon configuration is invalid, while preserving desktop metadata and the website and making no daemon request.

#### Scenario: Invalid configuration does not block About
- **WHEN** the user opens About with an invalid daemon configuration
- **THEN** the About screen shows the desktop version and website, marks the daemon version unavailable, and performs no ping or other daemon I/O

### Requirement: Native windows open centred
When Settings, About, Logs, or Metrics is presented, the application SHALL centre the window on the screen before ordering it in front and making it key.

#### Scenario: All native windows are centred
- **WHEN** Settings, About, Logs, or Metrics is presented
- **THEN** the window is centred before it is ordered in front and made key

### Requirement: Launch Harness for running engines
The application SHALL show a **Launch Harness** command in the per-engine section of the **Engines** submenu only for engine instances whose daemon state is `running` and whose reported data includes an engine endpoint port and a model or served name. The command SHALL NOT be shown for stopped, crashed, idle, or otherwise non-running instances, or when the endpoint port or model name is missing.

#### Scenario: Running engine with endpoint and model
- **WHEN** the daemon reports a running engine with an engine endpoint port and a model or served name
- **THEN** the engine's submenu section contains an enabled **Launch Harness** item

#### Scenario: Non-running engine
- **WHEN** the daemon reports a stopped or crashed engine with an endpoint and model
- **THEN** the engine's submenu section contains no **Launch Harness** item

#### Scenario: Running engine without launchable data
- **WHEN** a running engine reports no engine endpoint port or no model or served name in its instance or metrics
- **THEN** the engine's submenu section contains no **Launch Harness** item

### Requirement: Harness launch uses daemon-reported engine data
Selecting **Launch Harness** SHALL open a new terminal window and run the discovered Spinloop CLI as `harness add` followed by `harness open`, chained so `open` runs only if `add` succeeds. The `harness add` arguments SHALL be built from the daemon-reported instance and metrics, daemon-supplied values SHALL be quoted so they cannot break out of the typed command, and the launch SHALL make no daemon request and carry no credential.

#### Scenario: Local engine launch
- **WHEN** the user selects **Launch Harness** for a running engine reporting runner `llamacpp`, served name `my-model`, context `32768`, and endpoint port `9931` with no host or path
- **THEN** the terminal runs `harness add -p llamacpp -m my-model -u http://127.0.0.1:9931/v1 -c 32768` followed by `harness open` using the discovered CLI

#### Scenario: Remote engine uses the reported endpoint
- **WHEN** the user selects **Launch Harness** for a running engine whose daemon reports host `node.example.com`, port `8000`, and path `/v1`
- **THEN** the `harness add` base URL uses `node.example.com` and port `8000` rather than a loopback default

#### Scenario: Missing runner and context fall back safely
- **WHEN** a running engine reports a model and endpoint port but no runner and no context size
- **THEN** the launch uses provider `openai-compatible` and omits the context flag
- **AND** the model is the first available of the instance's served name, the instance's model, the metrics' served name, and the metrics' model ID, and a missing host or path defaults to `127.0.0.1` and `/v1`

#### Scenario: Engine stopped before selection
- **WHEN** the user selects **Launch Harness** but the engine is no longer running or no longer launchable at selection time
- **THEN** no terminal is opened and no `harness add` or `harness open` command runs

### Requirement: Terminal selection for harness launches
The application SHALL open harness launches in a new window of Terminal.app or iTerm2. A stored terminal-program override SHALL take precedence over environment detection, and undetected or unrecognised values SHALL fall back to Terminal.app. The override parser SHALL accept `Terminal`, `Terminal.app`, `Apple_Terminal`, `iTerm`, `iTerm2`, and `iTerm.app` case-insensitively, treat blank as auto-detect, and reject other values.

#### Scenario: Settings override wins
- **WHEN** Settings stores `iTerm2` as the terminal program and `TERM_PROGRAM` is `Apple_Terminal`
- **THEN** the harness launch opens a new iTerm2 window

#### Scenario: Environment detection
- **WHEN** no terminal override is stored and `TERM_PROGRAM` is `iTerm.app` or `LC_TERMINAL` is `iTerm2`
- **THEN** the harness launch opens a new iTerm2 window
- **AND** `TERM_PROGRAM` or `LC_TERMINAL` set to `Apple_Terminal` opens a new Terminal.app window

#### Scenario: No detection falls back
- **WHEN** no terminal override is stored and neither `TERM_PROGRAM` nor `LC_TERMINAL` identifies Terminal.app or iTerm2
- **THEN** the harness launch opens a new Terminal.app window

#### Scenario: Invalid override is rejected
- **WHEN** the user saves a terminal program value the parser does not accept
- **THEN** Settings reports an error, stores nothing, and applies no settings change

### Requirement: Settings terminal program
Settings SHALL include a **Terminal program** field that stores the terminal-program override in app preferences under `spinloop.terminalProgram`. Clearing the field SHALL remove the override and restore auto-detection. The field SHALL be shown with an auto-detect placeholder when no override is stored, and the value SHALL be a non-credential preference.

#### Scenario: Terminal override is saved
- **WHEN** the user saves Settings with the terminal program field set to `iTerm2`
- **THEN** `spinloop.terminalProgram` is stored as `iTerm2` and harness launches use iTerm2

#### Scenario: Terminal override is cleared
- **WHEN** the user saves Settings with the terminal program field cleared after a previous override
- **THEN** `spinloop.terminalProgram` is removed and harness launches return to auto-detection

### Requirement: Show Metrics command in the menu
The application SHALL provide an enabled top-level **Show Metrics** command, followed immediately by a separator before **Settings…** and **About…**. The command SHALL be enabled whether or not the daemon is connected. It SHALL be the first menu item when no engines are running or the daemon is disconnected, and SHALL immediately follow the running-engine status item when at least one engine is running. The metrics window explains the no-data states itself.

#### Scenario: Command present when connected
- **WHEN** the daemon is connected and reports two running engines and the menu is built
- **THEN** the first item is **2 engines running**, the second is enabled **Show Metrics**, and the third is a separator before **Settings…** and **About…**
- **AND** no **Daemon: running** item is shown

#### Scenario: Command present when not connected
- **WHEN** the daemon is not connected and the menu is built
- **THEN** the first item is enabled **Show Metrics** and the second is a separator before **Settings…** and **About…**

### Requirement: Running-engine status menu item
The application SHALL show one disabled top-level status item with a green circle icon immediately above **Show Metrics** when a ping-verified daemon reports running engines. The title SHALL be **1 engine running** for one and **N engines running** for N greater than one. It SHALL NOT show the item otherwise or show **Daemon: running**. Adding or removing it SHALL wait until all open menus close.

#### Scenario: One engine is running
- **WHEN** the connected daemon reports one running engine and the menu is built
- **THEN** the first item is the disabled **1 engine running** status with a green circle icon, the second is enabled **Show Metrics**, and the third is a separator

#### Scenario: Multiple engines are running
- **WHEN** the connected daemon reports two running engines and the menu is built
- **THEN** the first item is the disabled **2 engines running** status with a green circle icon, the second is enabled **Show Metrics**, and the third is a separator
- **AND** exactly one running-engine status item is shown and no **Daemon: running** item is shown

#### Scenario: No engines are running
- **WHEN** the connected daemon reports only stopped, crashed, idle, or otherwise non-running engines
- **THEN** no running-engine status item is shown and **Show Metrics** is the first item

#### Scenario: Daemon disconnects with a previously running engine
- **WHEN** a later ping fails after the status item was shown
- **THEN** the status item is removed and **Show Metrics** becomes the first item

#### Scenario: Running count changes between positive values
- **WHEN** the running count changes from one to two while a menu is open and no other menu structure changes
- **THEN** the existing status item is retained and its title updates to **2 engines running** in place
- **AND** the engine submenu title updates to **Engines (2 running)**

#### Scenario: Running state changes while a menu is open
- **WHEN** the last running engine stops or the first engine starts while any application or status menu is open
- **THEN** the existing menu hierarchy remains intact until every open menu closes
- **AND** the latest status-item visibility is then rendered

### Requirement: Menu section order
When connected, the top-level menu SHALL order **Show Metrics**, one separator, **Engines** and **Aliases**, one separator, **Settings…** and **About…**, one separator, the daemon lifecycle and status rows, one separator, then **Quit Spinloop Desktop**. When disconnected, **Engines** and **Aliases** are omitted without leaving adjacent separators. The optional running-engine count remains above **Show Metrics**.

#### Scenario: Connected menu order
- **WHEN** the daemon is connected with no running engines and the app-owned daemon is running
- **THEN** the top-level order is **Show Metrics**, separator, **Engines (0 running)**, **Aliases**, separator, **Settings…**, **About…**, separator, **Stop Spinloop**, separator, **Quit Spinloop Desktop**

#### Scenario: Disconnected menu order
- **WHEN** the daemon is disconnected and a daemon error and connection-status row are visible
- **THEN** the top-level order is **Show Metrics**, separator, **Settings…**, **About…**, separator, **Start Spinloop**, the daemon error, **Not connected to a daemon**, separator, **Quit Spinloop Desktop**
- **AND** no separator appears between **Start Spinloop** and the daemon status rows

### Requirement: Menu separators are not duplicated
One separator SHALL immediately follow **Show Metrics**. The application SHALL NOT emit adjacent separator items in the top-level menu or any submenu.

#### Scenario: Running-engine status is present
- **WHEN** the running-engine count item is shown above **Show Metrics**
- **THEN** the item immediately after **Show Metrics** is still one separator

#### Scenario: Engine section already ends with a separator
- **WHEN** an engine section has appended its separator and **Stop All Engines…** is added
- **THEN** only one separator appears before **Stop All Engines…**

#### Scenario: Optional daemon rows or sections are absent
- **WHEN** optional lifecycle rows are absent or the disconnected menu omits **Engines** and **Aliases**
- **THEN** separator insertion does not produce adjacent separators

### Requirement: Sparklines use a fixed sample interval
Sparkline samples SHALL draw at a fixed horizontal interval instead of stretched across the chart width. The 60 most recent samples span the full width with the newest sample at the right edge, and samples beyond that SHALL scroll off the left edge. The interval SHALL be the same in the **Engines** submenu and the **Metrics** window, and missing samples SHALL remain gaps at their interval positions.

#### Scenario: Short history does not stretch
- **WHEN** a sparkline has fewer retained samples than the 60-sample capacity
- **THEN** adjacent samples sit at the same interval a full-width chart uses
- **AND** the line is anchored at the right edge with the remaining width empty

#### Scenario: Full-width history spans the chart
- **WHEN** a sparkline has 60 or more retained samples
- **THEN** the 60 most recent samples span the full chart width with the newest sample at the right edge

#### Scenario: History beyond the capacity scrolls
- **WHEN** a sparkline has more than 60 retained samples and a newer sample arrives
- **THEN** only the 60 most recent samples draw and the oldest samples drop off the left edge

#### Scenario: Gaps keep their interval positions
- **WHEN** a retained sample within the drawn window is missing
- **THEN** the line breaks at that sample's fixed-interval position instead of closing the gap or drawing zero
