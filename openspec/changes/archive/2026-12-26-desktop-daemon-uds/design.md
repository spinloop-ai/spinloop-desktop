# Design

## Context

The desktop core already abstracts daemon I/O behind `HTTPTransport`, and `URLSessionDaemonClient` applies URL validation, bearer authentication, redirect refusal, bounded response handling, and sanitised errors. The app currently constructs that client with an HTTP URL and stores the config directory and daemon URL in preferences or environment variables. The core repository's fetched `origin/main` now provides `spinloop daemon --api-socket`, a default `<config-dir>/daemon/spinloop.sock` path, owner-only socket checks, and HTTP-over-UDS clients. The desktop app must provide the equivalent client transport and own only the daemon process it launches.

## Goals / Non-Goals

**Goals:**

- Keep transport selection, socket validation, process ownership, settings persistence, and AppKit presentation independently testable.
- Reuse the existing daemon client for instance, alias, metrics, logs, and stop operations regardless of transport.
- Make UDS the default while retaining an explicit HTTP(S) override and no silent fallback.

**Non-Goals:**

- No new daemon API, engine lifecycle semantics, credential storage, shell-profile sourcing, or adoption of an externally managed daemon.
- No background log polling or direct daemon log-file access.

## Decisions

### Connection settings and transport selection

Add a core connection-settings value containing the non-credential CLI path, configuration directory, socket path, and optional HTTP(S) URL. Resolve the configuration directory using the existing explicit-setting/environment/home rules. If no HTTP URL is explicitly selected, use `<configuration-directory>/daemon/spinloop.sock`; an explicit socket path overrides that default. A valid HTTP(S) URL selects the existing URLSession transport. Accept filesystem socket paths and the core `unix:`/`unix://` endpoint forms, rejecting empty, abstract, NUL-containing, credential-bearing, query, and fragment forms. Never retry a failed UDS request over TCP.

### HTTP over a validated Unix socket

Implement a core `HTTPTransport` using BSD sockets rather than relying on `URLSession` to dial UDS. Use a logical loopback HTTP URL for the existing client preflight, send one HTTP/1.1 request per connection with `Connection: close`, and parse bounded `Content-Length` and chunked responses into the existing `Data`/`URLResponse` result. Apply timeout and cancellation off the main actor. Before connecting, use no-follow filesystem checks for the socket and parent directory: real directory/socket types, current-user ownership, and no group/other permission bits. Preserve the existing bearer header and redirect behaviour; never use a proxy or fall back to TCP. A custom `URLProtocol` was considered, but direct transport keeps the HTTP parser and socket lifecycle explicit and testable on the app's macOS target.

### App-owned daemon process controller

A core process controller launches the configured CLI directly with `Process`, using arguments `daemon`, `--api-socket`, and the selected socket path, plus the resolved `SPINLOOP_CONFIG_DIR` environment value. It does not invoke a shell. The controller retains the exact `Process` instance and process identifier, waits with a bounded readiness deadline, drains bounded output, and clears ownership when the child exits. It never deletes a pre-existing socket or adopts an existing listener; startup fails with a sanitised diagnostic instead. Stop and application shutdown signal only that retained child, with confirmation for the menu action and no engine stop-all request. A PID file or process-name lookup is not used for ownership because PID reuse and unrelated daemons make them unsafe. A bounded termination wait may escalate only for the same retained child.

### Native AppKit settings and menu integration

Add a reusable AppKit settings window with labelled text fields and Save/Cancel controls for CLI path, configuration directory, socket path, and daemon URL. It stores only those non-credential values; token providers and environment credentials remain unchanged. Saving applies a new client/connection configuration, reloads aliases, and refreshes status. Replace **Choose Config Directory…** with **Settings…**. Add **Start Spinloop** and **Stop Spinloop** actions with explicit running/starting/stopping states and sanitised errors; engine alias and instance controls remain separate.

## Risks / Trade-offs

- **Manual HTTP parsing can miss protocol edge cases** → support bounded Content-Length and chunked bodies, reject malformed responses, and test against a real UDS daemon before release.
- **Process ownership can become unsafe after relaunch or PID reuse** → retain only the exact child `Process`, never persist or rediscover ownership by PID, and refuse unowned sockets.
- **UDS permissions vary by filesystem** → perform the same owner-only checks as the core client and report a generic actionable connection failure without exposing paths or credentials in the menu.
- **Changing the default can disrupt TCP-only setups** → document the explicit HTTP(S) Settings override and the need to start the UDS daemon or migrate the preference.

## Migration Plan

Read existing config-directory and daemon-URL preferences during the transition. Existing HTTP URL preferences continue to select HTTP; users without one move to the default UDS path and must use **Start Spinloop** or choose an HTTP URL in Settings. No credentials are migrated or written. Rollback removes the new transport, process controller, and settings window while restoring the previous HTTP client construction and config-directory panel.
