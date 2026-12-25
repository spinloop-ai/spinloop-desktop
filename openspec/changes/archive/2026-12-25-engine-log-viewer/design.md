# Design

## Context

The vendored daemon contract already defines `GET /v1/engines/{instanceId}/logs` and its bounded `LogsResponse`, including `missing` and cursor fields. The Swift client currently implements instance list, status, metrics, start, alias, and stop operations, but has no log model or method. `MenuBarController` rebuilds instance controls from daemon snapshots and has no window coordinator.

## Goals / Non-Goals

**Goals:**

- Expose logs for every identified instance, including stopped and crashed instances.
- Reuse the existing authenticated, URL-preflighted, redirect-refusing daemon transport.
- Present captured output in a native macOS window with manual refresh and safe failure states.

**Non-Goals:**

- No new daemon endpoint, direct log-file access, background polling, or external-editor fallback.
- No display of daemon response bodies, local log paths, credentials, or transport diagnostics.

## Decisions

- Add a `LogsResponse` model containing only the fields needed by the UI: `content`, `nextOffset`, `size`, `missing`, and `staleOffset`. The daemon's optional local `path` field is deliberately not modelled or rendered.
- Add `DaemonClient.logs(instanceId:)` using the existing instance-ID validation/escaping and `makeRequest` path. Omitting query parameters requests the daemon's bounded current tail; manual refresh repeats that request. This keeps the first implementation small while preserving the contract's cursor fields for future clients.
- Add a small AppKit log-window controller with a title, read-only text view in a scroll view, and **Refresh** button. `MenuBarController` owns one reusable window and retargets it when another instance is selected. Requests are generation-checked so a late response cannot replace a newer selection; there is no polling task.
- Missing responses produce a distinct “no log exists” message. HTTP and transport errors use the existing sanitised `DaemonClientError` descriptions. The window never reads `logPath` or writes log content to disk.
- Extend contract tests to cover the already-vendored logs route and response schema, and add client/UI tests for all states, escaping, authentication, refresh, missing logs, and sanitised failures. Update `macos/README.md` with the new menu action and window behaviour.

## Risks / Trade-offs

- A single reusable window means only one instance's log is visible at a time; selecting another instance retargets it rather than creating unbounded windows. This is intentional to keep the menu-bar app lightweight.
- The initial view is a bounded tail, not a complete log or an interactive cursor browser. Manual refresh is sufficient for the requested diagnosis workflow and avoids background network traffic.
- Daemon log content can contain sensitive operational output. It is shown only in the user-opened window and is never written to preferences, logs, or temporary files.

## Migration Plan

No daemon migration is required. The app remains compatible with the existing vendored contract; older daemon responses without optional fields decode as missing values. Rollback removes the menu action and window controller without changing daemon state.
