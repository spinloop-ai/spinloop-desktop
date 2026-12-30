# Design

## Context

`MenuBarController.rebuildMenu()` builds a per-instance section in the **Engines** submenu with disabled status/chart items plus **Stop** and **View Logs…** actions. `EngineInstance` already decodes `runner`, `model`, `servedName`, `contextSize`, and an `engine` endpoint (`host`, `port`, `path`, `loopbackOnly`, `requiresKey`), and `EngineMetrics` carries the same identity fields as fallbacks. `CLIDiscovery` resolves an explicit CLI path, known locations, then `PATH`. Settings stores four non-credential values in `UserDefaults` through `SettingsWindowController`. The installed CLI exposes `spinloop harness add` (`-p/--provider`, `-m/--model`, `-u/--base-url`, `-c/--context`) and `spinloop harness open`.

## Goals / Non-Goals

**Goals:**

- Offer **Launch Harness** only for running engines with enough reported data to build a launch.
- Build `harness add` from daemon-reported instance and metrics data, then run `harness open`, in a new terminal window.
- Let a Settings terminal-program value override detection, with `TERM_PROGRAM` / `LC_TERMINAL` detection and a Terminal.app fallback.

**Non-Goals:**

- No new daemon endpoint or daemon behaviour; no reading of alias sources, presets, or local config to find a model or address.
- No harness-name display: the CLI chooses the active harness at launch time, so the item is always **Launch Harness**.
- No credential handling: `harness add` runs in the user's terminal, so any API key comes from that shell's environment exactly as with a manual `spinloop` invocation.
- No support for terminals other than Terminal.app and iTerm2.

## Decisions

### Launch construction

Add pure logic in `SpinloopDesktopCore` (`HarnessLaunch`) that maps an `EngineInstance` plus optional `EngineMetrics` to a launch or `nil`:

- Require `state.isRunning`, a positive endpoint `port`, and a non-blank model name. The model name is the first non-blank of instance `servedName`, instance `model`, metrics `servedName`, metrics `modelId`, because that is the name the engine answers to at its own endpoint.
- Use the runner as the provider, falling back to the generic `openai-compatible` provider when no runner is reported.
- Build the base URL as `http://<host>:<port><path>`, defaulting a missing host to `127.0.0.1` (the daemon reports no host for a local engine) and a missing path to `/v1`. Include `-c <contextSize>` only when a positive context size is reported.
- Reject values containing line breaks, so daemon-supplied text cannot split the typed command.
- Shell-quote every token with single quotes (escaping embedded quotes) and run the two commands as `<cli> harness add … && <cli> harness open`, so `open` runs only when `add` succeeds.

The CLI executable is resolved at click time with `CLIDiscovery.resolve(configured: connection?.cliPath, environment:)` and falls back to the bare name `spinloop` when nothing resolves, matching the daemon-launch discovery rules without failing the launch on a stale configured path.

### Terminal selection and launching

A pure `TerminalProgram` resolution takes an optional Settings override first, then `TERM_PROGRAM` (`iTerm.app`, `Apple_Terminal`), then `LC_TERMINAL` (`iTerm2`, `Apple_Terminal`), then Terminal.app. The override parser accepts `Terminal`, `Terminal.app`, `Apple_Terminal`, `iTerm`, `iTerm2`, and `iTerm.app` (case-insensitive); blank means auto-detect and anything else is invalid.

The AppKit layer builds an `osascript` argument list, not a shell string: Terminal.app uses `tell application "Terminal" to do script "…"` in a new window; iTerm2 uses `create window with default profile` then `write text` on its session with a trailing return. The typed command is escaped for the AppleScript string (backslash and double quote), and the script is passed to `/usr/bin/osascript` as discrete arguments. The launcher is injectable so tests capture the script instead of opening a terminal; failures set a sanitised menu error and open nothing.

The menu action looks the instance up again by ID at click time and re-checks that it is still running and launchable, mirroring **Stop** and **View Logs…**. A `harnessLaunchable` flag on the engine menu snapshot keeps menu identity stable while the snapshot is unchanged.

### Settings

Add a fifth Settings field, **Terminal program**, stored under `spinloop.terminalProgram`. It is validated with the same parser before any field is stored or applied, so an invalid value leaves the window open with an error and changes nothing. Blank clears the override and restores auto-detection. The window grows to fit the extra field.

## Risks / Trade-offs

- **[Missing host]** A daemon that reports no host leaves the harness pointing at loopback, which is wrong for a remote daemon that omits the host → use the loopback default only when the daemon reports no host, and document that the daemon-reported host wins when present.
- **[Daemon-supplied text]** Model, runner, and host come from the daemon → single-quote shell escaping, AppleScript string escaping, and line-break rejection keep them as single arguments.
- **[Terminal detection]** A GUI app launched from Finder often has no `TERM_PROGRAM` → detection falls back to Terminal.app, and the Settings override exists for users who want iTerm2 regardless.
- **[Harness add failure]** A bad provider or missing API key fails in the terminal → `open` is chained with `&&`, so the user sees the failure instead of a harness pointed at nothing.

## Migration Plan

No persisted-settings migration: an absent `spinloop.terminalProgram` means auto-detect, as before. Rollback is the previous desktop app bundle. The change is archived only after strict OpenSpec validation and the Swift test suite pass.
