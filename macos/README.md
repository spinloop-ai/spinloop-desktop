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

## Configuration and launchd

The app reads Spinloop's `config.json` read-only and offers the registered alias names in stable order. It does not read the alias's Spinloop source, `.env`, `ENV`, or presets, and it does not invoke a CLI to start an alias. The selected daemon resolves the name in its own machine-local registry; a remote daemon must have that alias registered there too. For a GUI or launchd launch, configure:

- `SPINLOOP_CONFIG_DIR`: Spinloop's config directory, used verbatim for the read-only menu registry.
- `SPINLOOP_DAEMON_URL`: daemon API URL, defaulting to `http://127.0.0.1:4242`.
- `SPINLOOP_API_TOKEN`: bearer token for the daemon, when authentication is enabled. Supply it in the app/launchd process environment or through an injected token provider. It is used only in the Authorization header and is never written to app preferences, configuration files, request bodies, URLs, or logs.

**Choose Config Directory…** stores the non-credential config path as an ordinary app preference. Configuration resolution follows Spinloop: an explicit app setting wins, then `SPINLOOP_CONFIG_DIR`, then `$XDG_CONFIG_HOME/spinloop`, then `~/.config/spinloop`. A missing `config.json` is an empty alias registry; malformed JSON is shown as an error.

For launchd, supply the environment in the service definition or set the corresponding `defaults` keys (`spinloop.configDirectory` and `spinloop.daemonURL`) for the app. Do not rely on an interactive shell's exports. Non-loopback daemon URLs must use HTTPS; plain HTTP is accepted only for loopback daemons. A TLS-terminating reverse proxy is supported when the configured URL uses HTTPS.

## Status, metrics, and controls

The app lists instances from `GET /v1/engines` and reads `GET /v1/engines/{instanceId}/metrics` for each returned instance. The checked-in contract is `Contracts/openapi.yaml`; parsed contract tests and CI use that file, not a path in another repository.

The app refreshes every five seconds using the instance list plus per-instance metrics. Missing optional values are labelled **Unavailable**, never converted to zero. If a refresh fails, previous values are labelled **Stale data** and the error is shown in the menu. Refresh work is cancelled when a newer refresh starts.

**Start alias** calls `POST /v1/aliases/{alias}/start` with an empty JSON object. The daemon resolves its own Spinloop source, adjacent `.env`, `ENV`, presets, environment references, and deployment, then keeps any engine credential in a private per-instance key file. The app sends no source reference, environment, deploy config, serve arguments, or engine key. The returned `instanceId` is retained and the menu refreshes; daemon resolution, HTTP, and transport failures are shown as sanitised errors instead of reporting success. `GET /v1/aliases/{alias}` provides the same daemon-local metadata boundary for clients that need non-secret provider/model information.

Start, list, metrics, and stop use the configured daemon token provider. Daemon error responses and transport details are withheld from the UI; only generic HTTP status or connection diagnostics are shown. The app does not stop or replace another engine. Instance stop sends a non-empty `instanceId` to `POST /v1/stop`. **Stop All Engines…** is a separate destructive action and sends `{ "all": true }` only after the confirmation alert. Empty, blank, or ambiguous requests are rejected without network I/O. Quitting the app does not issue a stop request.

**View Logs…** is available for every identified running, stopped, or crashed instance. It opens a native macOS window containing the bounded tail returned by `GET /v1/engines/{instanceId}/logs`; **Refresh** reads a new tail on demand, with no background polling. Missing logs are reported distinctly, and request failures use sanitised diagnostics. The app does not read the daemon's log file directly or display its local `logPath`.

The app intentionally targets the multi-engine contract only; it does not emulate the retired singular status, metrics, logs, or deploy-config API.
