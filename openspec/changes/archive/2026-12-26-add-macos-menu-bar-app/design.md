# Design

## Context

The desktop repository contains OpenSpec scaffolding, a vendored daemon contract snapshot, and the new Swift app. The app targets the settled multi-engine daemon API: `GET /v1/engines` lists instances, `GET /v1/engines/{instanceId}` returns one instance's status, and `/metrics` and `/logs` are instance-scoped. `POST /v1/start` requires a complete deploy-config body and returns an instance ID; `POST /v1/stop` requires exactly one non-empty `instanceId` or `{ "all": true }`. The retired singular status, metrics, logs, and global deploy-config routes are not used or emulated.

The main repository's `internal/config/config.go` stores aliases in `config.json` and resolves the configuration directory in this order: `SPINLOOP_CONFIG_DIR`, `$XDG_CONFIG_HOME/spinloop`, then `~/.config/spinloop`. GUI and launchd processes cannot be assumed to inherit the shell's `PATH` or these variables.

## Goals / Non-Goals

**Goals:**

- Keep discovery, configuration/alias loading, daemon communication, presentation, and stop policy independently testable.
- Use the vendored `macos/Contracts/openapi.yaml` as the contract source for app contract tests and CI, making contract drift visible without an external repository path.
- Support status and metrics in a GUI even when launchd provides a minimal environment.
- Enable safe start and stop controls, with explicit instance identity and confirmation for whole-node stops.
- Document building, installing, configuring, and running the app.

**Non-Goals:**

- No daemon API implementation, cutover, or compatibility layer for the old singular API in this desktop repository.
- No cloud/fleet features, shell-profile sourcing, or persistence of daemon credentials or engine secrets in the app configuration.

## Decisions

### SwiftPM application with AppKit presentation

Add `macos/Package.swift` with separate core, AppKit application, executable, and test targets. Use AppKit `NSStatusItem` and menus for the menu-bar extra, with a reproducible bundle-packaging step that supplies `Info.plist` (`LSUIElement=true`) and compiled resources. This avoids imposing a newer SwiftUI `MenuBarExtra` deployment requirement and fits the repository's SwiftPM CI hook. An Xcode-only application was rejected because it would bypass that hook; a SwiftUI-only application was rejected because it adds an unnecessary OS-version constraint.

### Vendored OpenAPI-checked daemon client

Use a small `URLSession` client with Codable models for the multi-engine instance list, instance status, metrics, start, and error payloads. Add a contract test that parses `macos/Contracts/openapi.yaml` with the pinned Yams package and verifies the routes, request bodies, response references, and flattened schemas used by the client; the YAML remains the source of truth and is not read from the main repository. Refresh by listing instances and reading each instance's metrics with cancellation, configurable daemon address, and explicit connection/authentication/error states. Optional fields remain `nil` in the model and are rendered as unavailable, while failed refreshes mark previous data stale.

A generated client was considered, but a generator adds another pinned tool and CI input; the contract test provides the required drift protection with a smaller runtime footprint.

### Explicit discovery and CLI-based alias resolution

A discovery service uses an explicit app setting first, then known absolute Spinloop CLI locations, with `PATH` only as a fallback. Each `PATH` entry is treated as a directory and appended with the `spinloop` executable name; directories and non-executable files are rejected. The app invokes the CLI directly rather than sourcing a shell profile. Configuration discovery mirrors `internal/config/config.go`; an explicit app configuration-directory setting overrides the environment for the app and is passed to the CLI as `SPINLOOP_CONFIG_DIR`. The app reads the aliases map read-only, sorts alias names for stable menus, and re-reads the selected registration before starting so a stale menu cannot choose a different target.

Alias start loads the machine-local source, adjacent `.env`, Spinloop `ENV`, and any preset into an in-memory deployment plan before invoking the discovered CLI. The CLI has no JSON deploy-config export, so the app derives the runner-neutral `StartRequest` from that plan and sends the complete body to `POST /v1/start`. The CLI is invoked as `spinloop serve <explicit resolved source path or URL> --dry-run`, never with an independently resolved alias name. Relative hand-edited alias references follow Spinloop's working-directory rule; registered aliases normally contain absolute paths. After validation the app reloads the registration, source, preset, and `.env` and requires identical content before returning the plan. A stale menu, changed source, or changed preset therefore fails closed rather than validating one deployment and sending another. No temporary snapshot containing configuration or credentials is written. Absolute preset paths are used unchanged; relative paths resolve beside the Spinloop or its URL. The dry run and derivation share the Spinloop environment layers: `.env` fills only gaps, the process environment wins over `.env`, and Spinloop `ENV` instructions override both. The explicit app configuration directory is injected into both paths and remains authoritative for `SPINLOOP_CONFIG_DIR`. Rendering uses each runner's own canonical names and boolean dialect rather than applying llama.cpp rules to vLLM or MTPLX; vLLM context uses `max-model-len`, and raw computed context/parallelism flags are filtered before the daemon adds its own.

Credential handling is one policy across process, `.env`, `ENV`, preset, and `PARAM` layers. Hyphen, underscore, camelCase, and compact credential spellings are canonicalised before validation, layer merging, and flag rendering. A literal engine `api-key` is mapped to `StartRequest.engineApiKey` only for runners with daemon key-file support, so the daemon can use its private per-instance key file without placing the secret in `serveArgs`. An `api-key-file` path is not a secret and remains in `serveArgs` for those runners without the app reading or writing the key. The daemon start contract has no environment field, so `SPINLOOP_API_TOKEN` is the sole environment credential allowed, and only for daemon Authorization. Every expansion boundary applies that rule: direct or indirect references to the token in deployment scalars, `PARAM`, preset values, URLs, or non-authorization `ENV` instructions fail closed rather than interpolating it. Hugging Face `HF_TOKEN`, `HUGGING_FACE_HUB_TOKEN`, `hf-token`, and `hft`, plus environment-supplied engine credentials, fail closed before CLI execution, preset fetching, or daemon I/O. All preset-independent `PARAM` credential checks, including runner support, empty values, and conflicts, run before preset loading. Credential-named parameters and URL userinfo credentials are rejected without exposing values. All CLI output is treated as potentially sensitive and withheld on failure; errors carry only generic exit or termination context. Malformed environment references report only the instruction or location, never the raw value or reference. The starter and the long-lived controller client resolve the layered `SPINLOOP_API_TOKEN` at request time for start, list, metrics, and stop, including tokens supplied only by `.env` or `ENV`, without persisting or logging the token. The token provider applies the same environment and preset-independent policy, including the process-only/no-alias case, before any daemon request. With no selected alias, a single alias or aliases with one identical token are used; differing tokens fail closed instead of guessing. Daemon non-2xx bodies and transport diagnostics are never propagated to localized UI errors. The daemon owns the engine process and returns the new `instanceId`; the app never launches a foreground `serve --api` process or relies on the retired stored-config fallback. Resolution, process, HTTP, and exit failures are propagated as non-sensitive diagnostics to the menu.

The CLI executor drains stdout and stderr concurrently while waiting for process termination and performs blocking process work off the main actor, preventing large dry-run output from deadlocking the UI.

### Presentation and refresh lifecycle

The menu shows connection/state, instance identity, uptime, and available engine/host statistics, followed by alias-based controls and settings/error actions. A five-second polling task refreshes the daemon by listing instances and reading per-instance metrics. Refresh tasks are cancelled when a newer refresh starts or the app stops, and errors are visible in the menu rather than silently leaving apparently current data. Missing optional values are rendered as “Unavailable”; stale values are labelled and never presented as a fresh reading.

### Fail-closed stop policy

A stop policy sits in front of the daemon client. It requires exactly one of a non-empty `instanceId` or an explicitly confirmed `all:true`; missing, blank, or ambiguous requests send nothing. Instance stop controls are enabled whenever the vendored multi-engine contract provides instance identity. Stop-all is a separate destructive action and requires an explicit confirmation before the client is called; it is never the default action. The confirmation capability is not serialized into the daemon request, and a decoded `all:true` value is rejected unless the policy created it after confirmation. There is no fallback to the retired singular `/v1/stop` behaviour.

## Risks / Trade-offs

- **Vendored contract drifts from the daemon** → contract tests and CI read the checked-in YAML and fail with an actionable route/schema error; update the snapshot deliberately with the daemon contract.
- **Minimal launchd environment** → use explicit settings and absolute CLI/config discovery, and test with empty inherited environment variables.
- **Optional or stale statistics** → distinguish missing, failed, and stale values instead of converting absence to zero.
- **Credential exposure** → apply one canonicalising policy across process, `.env`, `ENV`, preset, and `PARAM` layers; preflight preset-independent credentials, map only supported engine keys to `engineApiKey`, preserve safe key-file paths, restrict `SPINLOOP_API_TOKEN` to Authorization-only expansion, and fail closed for all other credential forms without writing secrets to snapshots, logs, `config.json`, or errors.
- **Alias start lifecycle** → validate only the explicitly selected alias through the discovered CLI, send its complete deploy config to the configured daemon, and let the daemon own the instance; never infer a stop-all action from app termination or alias selection.
- **Release artifact** → tagged releases build the app on macOS and attach a deterministic zip containing the `.app` bundle; an initial tag without a changelog section uses the tag as notes rather than failing or inventing history.

## Migration Plan

This is an additive application with no existing app data migration. Implement and test the Swift package on macOS, inspect the built bundle and template assets, and run the contract and unit tests before enabling the CI Swift job. Rollback is removal of the new `macos/` package and any associated CI changes; no daemon or Spinloop configuration migration is required.

## Open Questions

- None for the app's target contract. The vendored multi-engine routes and stop schema are the settled input; any later daemon contract change must be vendored and tested deliberately rather than hidden behind a compatibility layer.
