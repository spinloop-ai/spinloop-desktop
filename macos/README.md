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

The app reads Spinloop's `config.json` read-only and offers the registered aliases in stable order. It does not source a shell profile. For a GUI or launchd launch, configure one or more explicit locations:

- `SPINLOOP_CLI_PATH`: absolute path to the `spinloop` executable.
- `SPINLOOP_CONFIG_DIR`: Spinloop's config directory, used verbatim.
- `SPINLOOP_DAEMON_URL`: daemon API URL, defaulting to `http://127.0.0.1:4242`.
- `SPINLOOP_API_TOKEN`: bearer token for the daemon, when authentication is enabled. It may come from the process environment, the selected alias's adjacent `.env`, or its Spinloop `ENV`; it is used at request time and is never written to the app's configuration or logs.

The same CLI and config paths can be selected with **Choose Spinloop CLI…** and **Choose Config Directory…** in the menu. They are stored as ordinary app preferences, not credentials. Without an explicit path, discovery tries `/usr/local/bin/spinloop`, `/opt/homebrew/bin/spinloop`, `/usr/bin/spinloop`, `~/.local/bin/spinloop`, and finally `PATH`.

Configuration resolution follows Spinloop: an explicit app setting wins, then `SPINLOOP_CONFIG_DIR`, then `$XDG_CONFIG_HOME/spinloop`, then `~/.config/spinloop`. A missing `config.json` is an empty alias registry; malformed JSON is shown as an error.

For launchd, supply the environment in the service definition or set the corresponding `defaults` keys (`spinloop.cliPath`, `spinloop.configDirectory`, and `spinloop.daemonURL`) for the app. Do not rely on an interactive shell's `PATH` or exports.

## Status, metrics, and controls

The app lists instances from `GET /v1/engines` and reads `GET /v1/engines/{instanceId}/metrics` for each returned instance. The checked-in contract is `Contracts/openapi.yaml`; parsed contract tests and CI use that file, not a path in another repository.

The app refreshes every five seconds using the instance list plus per-instance metrics. Missing optional values are labelled **Unavailable**, never converted to zero. If a refresh fails, previous values are labelled **Stale data** and the error is shown in the menu. Refresh work is cancelled when a newer refresh starts.

**Start alias** loads the resolved Spinloop, adjacent `.env`, Spinloop `ENV`, and preset into an in-memory plan before validating that exact source with the discovered CLI's dry run. The CLI receives the explicit resolved source path or URL, not an independently resolved alias name; derivation uses the preloaded content and sends the complete config to `POST /v1/start`. Registration, source, preset, and `.env` are checked again after validation, so any change fails closed instead of deploying different content. No secret-bearing snapshot is written. The dry run receives the same process, `.env`, `ENV`, and explicit `SPINLOOP_CONFIG_DIR` values used for derivation. The returned `instanceId` is retained and the menu refreshes; resolution, process, HTTP, and exit failures are shown instead of reporting success. Absolute preset paths are used absolutely, relative presets resolve beside the Spinloop, hand-edited relative aliases follow Spinloop's working-directory rule, process environment values win over `.env`, Spinloop `ENV` instructions override both, and the explicit app `SPINLOOP_CONFIG_DIR` remains authoritative for that variable. Runner-specific flag dialects are preserved, including vLLM's `max-model-len` context mapping and raw-flag reconciliation.

CLI failures include generic exit-status context; raw stdout/stderr is never shown. Malformed environment references identify only the instruction or location, never the value. Start, list, metrics, and stop all resolve `SPINLOOP_API_TOKEN` at request time from the selected alias's layered environment, including tokens supplied only by `.env` or `ENV`. The token provider applies the same credential policy, including the process-only/no-alias case, before any daemon request. Without a selected alias, a single alias or aliases with one identical token are used; differing tokens fail closed rather than guessing. Tokens are never persisted in `UserDefaults` or logs. `SPINLOOP_API_TOKEN` is restricted to Authorization: direct or indirect references in deployment fields, preset URLs, arguments, or non-authorization `ENV` values are rejected. Daemon error responses and transport details are withheld from the UI; only generic HTTP status or connection diagnostics are shown.

Credential spellings are canonicalised across hyphen, underscore, camelCase, and compact forms. Literal engine `api-key` values in a preset or `PARAM` are sent as `engineApiKey` only for runners with daemon key-file support; `api-key-file` paths remain in `serveArgs` without reading or writing the key. Preset-independent `PARAM` credential checks, including runner support, empty values, and conflicts, run before preset fetching. The start contract has no environment channel, so `SPINLOOP_API_TOKEN` is the only environment credential allowed, solely for daemon Authorization. Hugging Face `HF_TOKEN`, `HUGGING_FACE_HUB_TOKEN`, `hf-token`/`hft`, environment-supplied engine credentials, credential-named parameters, and URL userinfo credentials fail closed before CLI, preset-fetch, or daemon I/O, with no secret in the error. All CLI output is withheld on failure. The app does not stop or replace another engine. Instance stop sends a non-empty `instanceId` to `POST /v1/stop`. **Stop All Engines…** is a separate destructive action and sends `{ "all": true }` only after the confirmation alert. Empty, blank, or ambiguous requests are rejected without network I/O. Quitting the app does not issue a stop request.

The app intentionally targets the multi-engine contract only; it does not emulate the retired singular status, metrics, logs, or deploy-config API.
