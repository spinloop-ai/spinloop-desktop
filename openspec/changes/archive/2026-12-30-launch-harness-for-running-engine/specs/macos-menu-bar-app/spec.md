# Spec Delta

## ADDED Requirements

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
