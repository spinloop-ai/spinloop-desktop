# Tasks

## 1. Swift package and bundle

- [x] 1.1 Create `macos/Package.swift` with separate application and test targets; verify `swift package describe` succeeds from `macos/` and lists both targets.
- [x] 1.2 Add the AppKit application entry point and reproducible `.app` bundle packaging with `LSUIElement=true`; verify the built bundle's `Info.plist` with `plutil` and a bundle inspection test.
- [x] 1.3 Add the Spinloop menu-bar template icon and accessible name; verify an asset test checks template rendering and a light/dark menu-bar smoke check shows a legible icon.

## 2. Discovery and aliases

- [x] 2.1 Implement configuration-directory resolution and read-only alias loading matching `internal/config/config.go`; verify unit tests cover `SPINLOOP_CONFIG_DIR`, `XDG_CONFIG_HOME`, home fallback, explicit launchd overrides, malformed configuration, and stable alias ordering.
- [x] 2.2 Implement explicit CLI discovery and CLI-based alias selection without shell-profile sourcing; verify fake-CLI tests succeed with an empty inherited `PATH`, normal `PATH` fallback appends `spinloop` to directory entries, directories/non-executable files are rejected, and no CLI produces an actionable error.

## 3. Daemon contract and statistics

- [x] 3.1 Add a parsed OpenAPI contract test using the pinned Yams dependency that reads the vendored `macos/Contracts/openapi.yaml` and validates the client's routes, request bodies, response references, and flattened payload schemas; verify it passes without an external main-repository path and fails meaningful route/schema drift fixtures.
- [x] 3.2 Implement the daemon status/metrics client and cancellable refresh lifecycle; verify mocked-transport tests cover running responses, omitted optional statistics, authentication/connection failures, stale data, and cancellation.
- [x] 3.3 Render engine state, identity, uptime, available statistics, and alias-based controls in the menu; verify UI tests show available values, mark missing values unavailable, and provide an empty-alias state.

## 4. Safe starting and stopping

- [x] 4.1 Implement alias start through explicit CLI discovery, fresh machine-local alias resolution, CLI dry-run validation, deploy-config derivation, and `POST /v1/start` on the configured daemon URL; verify fake-transport/process tests prove the request body and returned `instanceId`, no request on resolution/process/HTTP failure, and error propagation. Keep the stop policy tests proving missing, blank, or ambiguous requests send nothing, an instance ID is required for instance stop, and explicit `all:true` is sent only after confirmation.
- [x] 4.2 Add instance stop and confirmation states for stop-all controls; verify UI/fake-client tests show the controls enabled for the vendored multi-engine contract and record no request until the required identifier or explicit confirmation is supplied.

## 5. CI and integration validation

- [x] 5.1 Update the Swift CI job to enter `macos/`, run its build/tests, and use only the vendored OpenAPI contract; verify the workflow YAML and a CI-equivalent command succeed on macOS.
- [x] 5.2 Run the complete Swift build/test suite and a launchd-style smoke test with minimal environment; verify all tests pass, the `.app` bundle has `LSUIElement=true`, and discovery/status behavior works without shell `PATH` or configuration variables.
- [x] 5.3 Run the repository-pinned OpenSpec validation; verify `./node_modules/.bin/openspec validate --all --strict` from the repository root completes successfully.

## 6. Documentation

- [x] 6.1 Update the repository README and `macos/README.md` with build/install, template icon, status/metrics, aliases, explicit GUI/launchd discovery, and safe start/stop behaviour; remove superseded scaffolding/no-docs wording from the planning artifacts.

## 7. Review remediation

- [x] 7.1 Drain CLI stdout/stderr concurrently and move blocking process work off the main actor; verify large-pipe-output tests complete without deadlock and the menu remains responsive.
- [x] 7.2 Build and attach a reproducible `.app` zip to tagged GitHub releases, inspect the bundle/archive in CI, and allow an initial release without an existing changelog entry.
- [x] 7.3 Run Swift release hooks from `macos/` using `macos/Package.swift`; remove stale retired-route descriptions and align the README refresh description with list-instances plus per-instance metrics behaviour.

## 8. Alias resolution review fixes

- [x] 8.1 Preserve supported engine API-key and key-file semantics without discarding credentials or exposing secrets; fail closed for Hugging Face tokens and unsupported credential forms, with request-body and no-request tests.
- [x] 8.2 Resolve absolute preset paths absolutely and relative paths beside the Spinloop; add absolute and relative preset tests.
- [x] 8.3 Match Spinloop environment precedence (process environment over `.env`, with Spinloop `ENV` last) and test model, quant, context, and serve-argument changes.
- [x] 8.4 Use runner-specific canonical and boolean dialect behaviour; verify llama.cpp, vLLM, and MTPLX rendering for true and false values.

## 9. Second alias-resolution review fixes

- [x] 9.1 Reject `hf-token` and `hft` for every supported runner without sending a request or exposing the value; cover vLLM and MTPLX as well as llama.cpp.
- [x] 9.2 Sanitise production `ProcessCLIExecutor` failures and resolver-thrown failures so credential-bearing stdout/stderr cannot reach UI errors or logs; test the real throwing process path.
- [x] 9.3 Load the source and layered environment before dry-run validation, using the same snapshot for derivation and keeping the explicit `SPINLOOP_CONFIG_DIR` consistent; test `.env`-only values and config-directory expansion.
- [x] 9.4 Use vLLM `max-model-len` for context fallback and filter raw computed context/parallelism flags; test explicit and preset context precedence without duplicate flags.

## 10. Third alias-resolution review fixes

- [x] 10.1 Treat all raw CLI output as potentially sensitive and return only generic exit/termination context from production and resolver failures; test arbitrary secret-only process output.
- [x] 10.2 Remove raw environment values and references from resolution errors, returning instruction/location-only malformed-reference errors and testing malformed `ENV` instructions and `.env`-derived validation failures.
- [x] 10.3 Return the layered environment snapshot with alias resolution and use its `SPINLOOP_API_TOKEN` for daemon Authorization; test `.env`-only, `ENV`-only, and authentication-failure behaviour without persisting or logging tokens.

## 11. Layered credential and snapshot review fixes

- [x] 11.1 Apply one fail-closed credential policy across process, `.env`, `ENV`, preset, and `PARAM` layers; cover `ENV hft` and `.env HF_TOKEN`, preserve supported engine API-key mapping, and prove unsupported secrets do not reach CLI, requests, errors, or logs.
- [x] 11.2 Invoke dry-run with the explicit resolved source path/URL, preload source/preset content for derivation, and verify registration/source/preset/`.env` remain unchanged; cover cwd-relative aliases and production-path source/preset mutation tests without persisting secrets.
- [x] 11.3 Withhold daemon non-2xx bodies, transport diagnostics, and decoder details from localized errors; add daemon-echo and UI-menu disclosure tests.
- [x] 11.4 Use request-time layered token resolution for start, list, metrics, and stop, including the long-lived controller client; cover `.env`-only and `ENV`-only tokens, selected aliases, ambiguity, and non-persistence. Update OpenSpec and user documentation without archiving the change.

## 12. Unified credential policy review fixes

- [x] 12.1 Canonicalise hyphen, underscore, camelCase, and compact API-key spellings before policy validation, layer merging, and flag rendering; test PARAM, preset, `.env`, and `ENV` layers without secret disclosure in `serveArgs`.
- [x] 12.2 Restrict `SPINLOOP_API_TOKEN` to daemon Authorization at every expansion boundary, rejecting direct and indirect deployment references in scalars, `PARAM`, presets, URLs, and non-authorization `ENV` values.
- [x] 12.3 Run all preset-independent credential and runner checks before preset loading or network I/O; prove remote presets are not requested for invalid `PARAM` credentials.
- [x] 12.4 Apply the unified policy to token-provider resolution, including invalid `.env`/`ENV` layers and process-only environments; verify no daemon request is sent and update OpenSpec/docs without archiving.
