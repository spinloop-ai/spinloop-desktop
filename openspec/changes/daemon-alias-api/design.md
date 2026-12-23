# Design

## Context

The current desktop core contains a large Swift Spinloop/preset resolver and a CLI dry-run path. That code was necessary while the app sent a complete deploy config to `POST /v1/start`, but it duplicates the daemon's Go resolver and creates a credential boundary in the wrong process. The daemon now exposes allow-listed alias metadata and alias-start routes and owns per-instance engine credentials. The app still needs alias names for its menu and a daemon bearer token for authenticated requests.

## Goals / Non-Goals

**Goals:**

- Make the configured daemon the sole authority for alias resolution and deployment derivation.
- Keep the Swift client small, contract-tested, and safe for both loopback and remote HTTPS daemons.
- Remove the alias-start CLI/process path and the Swift Spinloop grammar.
- Preserve the existing multi-engine status, metrics, and explicit stop behaviour.

**Non-Goals:**

- No daemon API implementation or change to Spinloop's configuration grammar.
- No alias-list endpoint or automatic discovery of aliases on a remote daemon; the existing local registry supplies menu names, and the selected daemon validates each name.
- No persistence of daemon tokens or engine credentials in app preferences.
- No compatibility fallback to the retired singular routes or stored deploy-config start.

## Decisions

### Daemon API is the alias boundary

Extend the daemon client with alias metadata and alias-start operations. The client validates a plain alias name, percent-encodes it for the path, and uses `GET /v1/aliases/{alias}` and `POST /v1/aliases/{alias}/start`. Alias start sends an empty JSON object, never a `StartRequest`, `engineApiKey`, environment, source reference, or serve arguments. The existing explicit `start(_:)` operation remains for callers that already possess a deploy config, but the menu alias path does not call it.

The local `AliasStore` remains a read-only source of menu names. It is not used to read a Spinloop source or to derive a request. A remote daemon must have the selected alias registered on its own machine; metadata can be used by a client to confirm that daemon-local resolution without exposing configuration.

### Remove the Swift resolver from production alias flow

Replace `DaemonAliasStarter` with a thin alias API client and remove `SpinloopAliasResolver.swift` from the package. The menu controller no longer discovers or executes a CLI for alias start, and the generic CLI discovery/process execution utility and its menu action are removed as well. The old resolver-specific and process-output tests are replaced by transport tests that prove the exact route, empty body, authentication, response decoding, and no-request failure behaviour.

### Authentication is independent of engine configuration

The production daemon client uses the existing injected token-provider seam, with the process `SPINLOOP_API_TOKEN` as the default token source. The token provider no longer depends on `SpinloopAliasResolver`, `.env` parsing, Spinloop `ENV`, presets, or engine credentials. This makes authentication explicit for remote daemons and prevents the app from exporting daemon-local engine secrets. A loopback daemon that permits unauthenticated access continues to work without a token. Tokens remain in memory and are used only in the Authorization header.

### Transport preflight and error boundary

Before any daemon operation, the shared client rejects credential-bearing daemon URLs and non-loopback plain HTTP before token resolution or transport. Loopback HTTP is allowed for local development and the default daemon. A remote `http://` URL produces an actionable localized warning that remote daemon addresses must use HTTPS; the URL itself is never rendered. Redirect following is disabled: a redirect response is surfaced as a sanitised non-2xx error rather than forwarding credentials or a start body to an unchecked destination. All daemon responses use the same sanitised error boundary: non-2xx bodies and transport/decoder diagnostics are withheld, while the HTTP status remains available for actionable UI text. The vendored OpenAPI snapshot and parsed contract tests are updated with the alias routes and allow-listed schemas.

## Risks / Trade-offs

- **Remote alias names differ from local menu names** → the daemon returns a sanitised not-found/resolution error; users must register the same alias on that daemon. No local source fallback is attempted.
- **Launchd token configuration changes** → supply `SPINLOOP_API_TOKEN` in the launch environment or inject a token provider; the app does not read engine credentials or persist tokens.
- **Contract drift** → update the vendored OpenAPI snapshot and run parsed contract tests plus the full Swift suite in CI.
- **Plain HTTP remote endpoints** → fail closed before transport with an actionable HTTPS warning that does not disclose the URL.

## Migration Plan

Update the daemon contract and Swift models/client first, then replace the starter and controller wiring, remove obsolete resolver tests, and revise the macOS documentation. Run the complete Swift build/test suite, contract tests, OpenSpec strict validation, and bundle packaging checks. Rollback is to restore the prior branch; no Spinloop configuration migration is required.
