# Proposal

## Why

The desktop app currently speaks only HTTP to a daemon and exposes connection paths through environment variables or a config-directory panel. The core daemon now supports a private Unix domain socket, but the app cannot use it or manage the local daemon process, making a launchd-friendly desktop workflow unnecessarily difficult.

## What Changes

- **BREAKING:** Add a UDS-first daemon connection for the desktop app, using the configured socket path and preserving the existing authentication, redirect-refusal, response-bound, and error-sanitisation policies. HTTP(S) remains an explicit Settings override; there is no silent TCP fallback. Existing TCP-only users must start the UDS daemon or select an HTTP(S) URL in Settings.
- Add **Start Spinloop** and **Stop Spinloop** menu actions for an app-owned `spinloop daemon --api-socket <path>` child process. Start waits for the socket to become ready; stop requires confirmation and terminates only the process launched by the app.
- Replace URL/path configuration panels with a native macOS **Settings…** window for the Spinloop CLI path, configuration directory, UDS socket path, and HTTP(S) daemon URL. Credentials remain environment- or provider-supplied and are never persisted in app preferences.
- Add tests and documentation for transport selection, socket security, process lifecycle, settings behaviour, and failure states.

## Capabilities

### New Capabilities

- `desktop-daemon`: native desktop daemon connection, app-owned daemon lifecycle, and non-credential connection settings.

### Modified Capabilities

None. The existing app and log-viewer changes remain independent; this change does not alter the daemon API or engine stop semantics.

## Impact

Affects the Swift desktop core transport, AppKit menu and settings presentation, process management, tests, and `macos/README.md`. It consumes the UDS behaviour already present in the core repository's `origin/main`; no core daemon endpoint or inference routing change is required.
