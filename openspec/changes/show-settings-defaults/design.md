# Design

## Context

`SettingsWindowController.populateFields()` currently writes empty strings when preferences are absent. `save()` reads each field's `stringValue`, so copying a resolved default into that property would accidentally persist it as an explicit override. Configuration and socket defaults already have a shared resolver; CLI discovery currently lives with the daemon process controller.

## Goals / Non-Goals

**Goals:**
- Make the effective defaults visible without changing saved or applied connection behaviour.
- Reuse the existing configuration, socket, URL, and CLI discovery precedence.

**Non-Goals:**
- No new persisted settings, credentials, daemon API behaviour, or TCP fallback.
- No migration of existing preferences.

## Decisions

- **Use AppKit placeholder text, not field values.** Placeholders were selected over populated values so an untouched Settings save remains unset and continues to honour environment and home-directory discovery.
- **Resolve defaults through shared Core logic.** Reuse `DaemonConnectionResolver` for configuration directory, socket path, and endpoint selection. Extract or expose the existing CLI discovery so Settings and daemon launch use the same known paths and `PATH` fallback. Defaults generation is best-effort: an unavailable default leaves the placeholder empty rather than adding a new error when Settings opens; Save remains the validation boundary.
- **Represent the UDS choice explicitly.** With no HTTP(S) URL configured, use a clear `UDS (default)` placeholder rather than inventing a loopback TCP URL. An environment-provided URL remains the effective placeholder when no app preference overrides it.
- **Keep editing and saving unchanged.** Explicit field values continue through the existing validation and persistence path; placeholders are never read by Save.

## Risks / Trade-offs

- **Placeholder text could be mistaken for a saved value** → keep `stringValue` empty and use explicit default wording for UDS; test both placeholder and value state.
- **CLI discovery depends on the machine and launch environment** → share the production discovery implementation and inject it in UI tests rather than duplicating path rules.
- **Resolving a default could surface an unrelated invalid setting** → make placeholder generation non-throwing at display time and preserve the existing Save-time errors.

## Migration Plan

No data migration is required. Rollback only reverts the Settings display and shared discovery refactor; existing preferences and daemon behaviour remain compatible.
