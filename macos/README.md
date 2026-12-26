# Spinloop Desktop for macOS

Spinloop Desktop is an AppKit menu-bar extra for local Spinloop engine instances. It is a separate SwiftPM package; the daemon remains responsible for engine supervision.

## Build and install

From this directory:

```sh
swift build
swift test
./Scripts/package-app.sh
open .build/release/SpinloopDesktop.app
```

The packaging script creates a real `.app` bundle with `LSUIElement=true`, so the app appears in the menu bar rather than the Dock. `SpinloopIcon.icns` is a monochrome Spinloop mark; the running status item also sets `NSImage.isTemplate` so AppKit renders it correctly in light and dark appearances. Tagged releases attach `SpinloopDesktop.app.zip`, a reproducible archive made with `python3 Scripts/archive-app.py`.

## About and versions

**About…** opens a native window showing the desktop app's version and a link to [spinloop.ai](https://spinloop.ai). When the configured daemon is available, opening the window requests `GET /v1/ping` once and displays its reported `version`. If the daemon is unavailable or the response is invalid, the daemon version is **Unavailable** without hiding the desktop version or website link; there is no background polling.

Packaged apps use the exact HEAD tag without its leading `v` as the user-visible bundle version. Untagged development builds use `dev`. For a deterministic package check, pass an explicit version as the second argument: `./Scripts/package-app.sh release 1.2.3`.

## Configuration and launchd

The app offers aliases reported by the connected daemon through `GET /v1/aliases`; it does not read or parse the local machine's `config.json` alias registry. It does not read the alias's Spinloop source, `.env`, `ENV`, or presets, and it does not invoke a CLI to start an alias. The selected daemon resolves the name in its own machine-local registry; a remote daemon must have that alias registered there too. Entries reported as `missing` are shown as unavailable and cannot be started.

The app defaults to a Unix domain socket at `<resolved-config-dir>/daemon/spinloop.sock`. **Settings…** opens a native window for the Spinloop CLI path, configuration directory, UDS socket path, and optional HTTP(S) daemon URL. Unset fields show resolved defaults as placeholders; placeholders are not saved as explicit overrides. An empty daemon URL explicitly selects UDS; a valid HTTP(S) URL selects the existing TCP transport. UDS failures never fall back to TCP. Configuration resolution follows Spinloop: an explicit app setting wins, then `SPINLOOP_CONFIG_DIR`, then `$XDG_CONFIG_HOME/spinloop`, then `~/.config/spinloop`.

Existing `spinloop.daemonURL` preferences continue to select HTTP. If no URL preference or `SPINLOOP_DAEMON_URL` is present, the UDS default applies; an environment-provided URL is shown as a placeholder when no app preference overrides it. TCP-only setups must start the UDS daemon or select an HTTP(S) URL in Settings. The standalone **Choose Config Directory…** panel has been replaced by **Settings…**. Only the four non-credential path/URL values are stored in app preferences. `SPINLOOP_API_TOKEN` remains environment- or provider-supplied and is never written to preferences, configuration files, request bodies, URLs, or logs.

For launchd, supply the environment in the service definition or set the corresponding `defaults` keys (`spinloop.configDirectory`, `spinloop.cliPath`, `spinloop.socketPath`, and `spinloop.daemonURL`) for the app. Do not rely on an interactive shell's exports. Non-loopback daemon URLs must use HTTPS; plain HTTP is accepted only for loopback daemons. A TLS-terminating reverse proxy is supported when the configured URL uses HTTPS. UDS clients verify that the socket and its parent directory are owner-only before connecting or sending credentials.

**Start Spinloop** launches the configured or discovered CLI directly as `spinloop daemon --api-socket <path>` with the resolved `SPINLOOP_CONFIG_DIR`, then waits for the UDS endpoint to become ready. It refuses a pre-existing socket and never adopts or signals an unrelated daemon. **Stop Spinloop** requires confirmation and terminates only the child launched by the app, waiting for exit and escalating only for that same child. Quitting the app also cleans up only the app-owned child; it does not issue an engine stop-all API request.

## Status, metrics, and controls

The app lists instances from `GET /v1/engines` and reads `GET /v1/engines/{instanceId}/metrics` for each returned instance. The checked-in contract is `Contracts/openapi.yaml`; parsed contract tests and CI use that file, not a path in another repository.

The app polls `GET /v1/ping` every five seconds and retains the returned daemon version for compatibility checks. A successful ping is followed by daemon alias, instance, and per-instance metrics refreshes. Missing optional values are labelled **Unavailable**, never converted to zero. If metrics fail, previous values are labelled **Stale data**; if ping or the daemon data refresh fails, the app is disconnected, aliases and **Stop All Engines…** are hidden, and other daemon-dependent actions are disabled. Local daemon lifecycle controls, Settings, and Quit remain available. Refresh work is cancelled when a newer refresh starts or the app shuts down.

**Start alias** is available only while the daemon is connected and calls `POST /v1/aliases/{alias}/start` with an empty JSON object. The daemon resolves its own Spinloop source, adjacent `.env`, `ENV`, presets, environment references, and deployment, then keeps any engine credential in a private per-instance key file. The app sends no source reference, environment, deploy config, serve arguments, or engine key. The returned `instanceId` is retained and the menu refreshes; daemon resolution, HTTP, and transport failures are shown as sanitised errors instead of reporting success. `GET /v1/aliases/{alias}` provides the same daemon-local metadata boundary for clients that need non-secret provider/model information.

Start, list, metrics, and stop use the configured daemon token provider. Daemon error responses and transport details are withheld from the UI; only generic HTTP status or connection diagnostics are shown. The app does not stop or replace another engine. Instance stop sends a non-empty `instanceId` to `POST /v1/stop`. **Stop All Engines…** is shown only while connected and is a separate destructive action that sends `{ "all": true }` only after the confirmation alert. Empty, blank, or ambiguous requests are rejected without network I/O. Quitting the app does not issue an engine stop-all API request; it terminates only an app-owned daemon child during shutdown.

**View Logs…** is available while connected for every identified running, stopped, or crashed instance. It opens a native macOS window containing the bounded tail returned by `GET /v1/engines/{instanceId}/logs`; **Refresh** reads a new tail on demand, with no background polling. Missing logs are reported distinctly, and request failures use sanitised diagnostics. The app does not read the daemon's log file directly or display its local `logPath`.

The app intentionally targets the multi-engine contract only; it does not emulate the retired singular status, metrics, logs, or deploy-config API.
