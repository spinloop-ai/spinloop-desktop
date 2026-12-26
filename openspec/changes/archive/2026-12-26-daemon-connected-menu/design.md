# Design

## Context

`MenuBarController.reloadAliases()` currently calls `AliasStore.load` on local `config.json`, and `rebuildMenu()` always emits aliases and **Stop All Engines…**. The client has no ping or alias-list operation, and refresh only fetches instances and metrics.

## Goals / Non-Goals

**Goals:**
- Make the daemon the sole alias source and make connectivity an observed state.
- Prevent disconnected menus from offering daemon-dependent actions.

**Non-Goals:**
- No local alias registry fallback or migration of `config.json`.
- No change to configuration-directory resolution needed by Settings or app-owned daemon launch.
- No engine stop-all behaviour change when connected.

## Decisions

- **Extend the daemon client with `ping()` and `listAliases()`.** Decode only allow-listed ping and alias-list models, including alias status and the ping response's daemon version for compatibility checks. Protocol defaults fail closed for older/test clients; the production client implements both routes with the existing authentication, redirect refusal, and bounded transport.
- **Remove local alias parsing.** Delete `ConfigDocument` and `AliasStore` from `Discovery.swift`, and move the remaining alias value type to the daemon-alias model layer. Keep `ConfigurationDiscovery` for Settings and daemon launch.
- **Use an explicit connectivity state.** Start disconnected; a periodic ping task sets connected only after a successful authenticated response and starts a data refresh. A failed or cancelled ping marks disconnected, hides aliases and stop-all, disables other daemon-dependent actions, and cancels stale work with generation checks. A later success refreshes aliases and instances and restores controls.
- **Keep local controls independent.** App-owned Start/Stop Spinloop, Settings, and Quit do not depend on ping. After an app-owned daemon becomes ready, ping/data refresh establishes the connection.
- **Update the vendored contract.** Add ping and alias-list paths/schemas and extend contract tests so missing or changed routes fail before the UI can rely on them.

## Risks / Trade-offs

- **Older daemons lack ping or alias listing** → fail closed as disconnected rather than falling back to local aliases or TCP; the core ping change must be deployed with the desktop update.
- **Ping and refresh races** → use generation/cancellation checks so an old response cannot re-enable a disconnected menu.
- **Missing alias entries** → preserve daemon status and disable start for `missing` entries instead of inventing a local reference.
- **Polling overhead** → reuse the existing refresh cadence unless a separate interval is needed, and cancel polling during shutdown.

## Migration Plan

No preference migration is needed. Existing configuration-directory settings remain valid, but alias display requires a daemon supporting ping and `GET /v1/aliases`; rollback is limited to the previous desktop release and does not restore local alias reads.
