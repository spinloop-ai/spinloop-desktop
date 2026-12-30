# Proposal

## Why

A running engine can be talked to from a coding harness, but the menu-bar app gives no way to start that harness pointed at the engine. Users have to find the engine's address by hand and configure the harness themselves, which is error-prone when the daemon reports a different host or port than the local default.

## What Changes

- Add a **Launch Harness** command to the per-engine section of the **Engines** submenu, shown only for engines whose daemon state is `running` and whose reported data is enough to build a launch (an engine endpoint port and a model or served name).
- Selecting it opens a new terminal window and runs the discovered Spinloop CLI as `harness add` with a provider, model, base URL, and context taken from the daemon-reported instance and metrics, followed by `harness open`. The base URL is built from the daemon-reported engine endpoint, so a remote daemon's served address works the same as a local one.
- Choose the terminal from a Settings override when one is set, otherwise from `TERM_PROGRAM` / `LC_TERMINAL` (iTerm2 or Terminal.app), falling back to Terminal.app.
- Add a **Terminal program** field to Settings to specify or override the terminal used for harness launches.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: running-engine **Launch Harness** command, harness launch built from daemon-reported engine data, terminal selection, and the Settings terminal-program option.

## Impact

Changes the Swift AppKit menu controller and Settings window, adds pure launch/terminal-selection logic to `SpinloopDesktopCore`, and adds tests for the menu, settings, and launch construction. No daemon endpoint, daemon behaviour, or credential handling changes; the launch runs the user's own CLI in a terminal using the terminal's shell environment.
