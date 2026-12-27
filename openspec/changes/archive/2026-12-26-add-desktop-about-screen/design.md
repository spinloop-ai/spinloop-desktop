# Design

## Context

`MenuBarController.rebuildMenu()` builds the menu and currently ends with Reload Aliases, Settings, and Quit. Settings and log windows provide reusable native-window patterns, while `DaemonClient`/`URLSessionDaemonClient` already provide authenticated GET requests, HTTP and UDS transports, redirect refusal, bounded responses, and sanitised failures. The vendored OpenAPI file has no ping route; `origin/feat/daemon-connected-menu` contains the daemon tag, `/v1/ping`, and `PingResponse` (`status: ok`, `version` string). The app bundle template currently hard-codes `CFBundleShortVersionString` to `1.0`, and packaging copies it unchanged.

## Goals / Non-Goals

**Goals:**

- Provide a native About screen with the desktop version, website link, and an on-demand daemon version.
- Keep ping contract-aligned and subject to the existing daemon security policy.
- Show the release tag version for exact-tag builds and `dev` for untagged development builds.

**Non-Goals:**

- No daemon implementation, engine lifecycle, credential-storage, or connection-setting changes.
- No background ping polling, new dependencies, or unrelated contract additions from the origin branch.

## Decisions

### Vendor only the ping contract

Copy the `daemon` tag, `/v1/ping` path, and `PingResponse` schema from `origin/feat/daemon-connected-menu` into `macos/Contracts/openapi.yaml`; do not import that branch's unrelated alias-list additions. Add a Codable ping response and a `DaemonClient.ping()` operation through the existing request pipeline. Contract tests will parse the vendored YAML and verify the route, required fields, and response schema rather than searching for text.

### Native About window and on-demand ping

Add a persistent AppKit About window controller patterned after the Settings and log windows, and add **About…** to the menu. Opening the window reads the desktop version and website link immediately, then starts one asynchronous ping request using the controller's current valid daemon client. Cancel or invalidate stale requests when the window/connection changes. A missing, invalid, or failed ping response sets only the daemon version to **Unavailable**; it does not hide the desktop version or link or expose response bodies, credentials, URLs, or transport details. Do not ping through a fallback client after invalid connection settings.

### Bundle version is tag-aware

Read the user-visible version from `CFBundleShortVersionString` through an injectable version provider. Change the development template value to `dev`. Update `package-app.sh` to write the copied bundle's short version as the exact HEAD tag without its leading `v`, or as `dev` when no exact tag exists; an explicit version argument can support deterministic packaging tests and CI. Leave the build-number field independent of the user-visible version. This avoids relying on a hard-coded `1.0` and keeps local and release packaging on the same path.

### Website link

Use an actionable link to `https://spinloop.ai`, opened through `NSWorkspace` with an injected opener for tests. No web view or new dependency is needed.

## Risks / Trade-offs

- **The origin branch contains unrelated contract changes** → copy only the ping tag, route, and schema, then run parsed contract tests.
- **A stale or invalid connection could produce unintended network I/O** → use only the current valid client and cancel/invalidate requests on connection changes.
- **Tag detection may be unavailable in source archives** → support an explicit packaging version and fall back to `dev` rather than guessing.
- **Asynchronous ping responses can arrive out of order** → use task cancellation and generation checks before updating the window.

## Migration Plan

No user settings or credentials are migrated, and existing daemon connections remain unchanged. Development and packaged builds gain the new version metadata; rolling back removes the About UI and ping client while restoring the previous bundle versioning and contract.
