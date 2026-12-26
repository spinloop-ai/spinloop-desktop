# Tasks

## 1. Connection settings and UDS transport

- [x] 1.1 Add connection-settings resolution and endpoint parsing for the CLI path, configuration directory, socket path, and HTTP(S) override; verify unit tests cover the default `daemon/spinloop.sock` path, explicit overrides, and invalid endpoint forms
- [x] 1.2 Implement the owner-only Unix-socket HTTP transport with bounded Content-Length/chunked parsing, timeout, and cancellation; verify real-socket tests cover requests, authentication, redirects, unsafe sockets, malformed responses, and no TCP fallback
- [x] 1.3 Integrate transport selection with the existing daemon client for instance, alias, metrics, logs, and stop operations; verify client tests pass for both UDS and HTTP configurations

## 2. App-owned daemon lifecycle

- [x] 2.1 Implement direct CLI daemon launch, bounded readiness, output handling, and exact child-process ownership; verify tests cover arguments/environment, startup failure, pre-existing sockets, and no shell or unrelated-daemon adoption
- [x] 2.2 Implement confirmed stop and app-shutdown termination for only the retained child; verify tests cover confirmation, wait/escalation, no child, PID-reuse protection, and absence of an engine stop-all request
- [x] 2.3 Add **Start Spinloop** and **Stop Spinloop** menu actions and lifecycle states; verify menu tests cover both actions, disabled/unowned states, and sanitised errors

## 3. Native settings and documentation

- [x] 3.1 Add the AppKit **Settings…** window and save/apply flow for all four non-credential paths, replacing **Choose Config Directory…**; verify UI tests cover fields, preference persistence, connection application, and absence of token storage
- [x] 3.2 Update `macos/README.md` with UDS defaults, HTTP override, daemon start/stop ownership, Settings, and migration behaviour; verify the documented commands and safety boundaries match the implementation

## 4. Integration verification

- [x] 4.1 Run `make`, contract tests, strict OpenSpec validation, and release packaging/bundle checks; verify all commands pass and the app retains `LSUIElement=true`
- [x] 4.2 Exercise an app-owned daemon through a real UDS socket and stop it through the controller; verify API requests succeed over UDS and shutdown leaves no app-owned child running

## Workflow follow-up

- Implemented after the user explicitly requested implementation.
- Review and archive the change after the PR update and joint testing are complete.
