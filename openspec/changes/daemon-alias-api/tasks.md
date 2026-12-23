# Tasks

## 1. Daemon alias contract and client

- [x] 1.1 Update `macos/Contracts/openapi.yaml` with the alias metadata/start routes, empty start request, allow-listed response schemas, authentication, and remote TLS behaviour; verify parsed contract tests cover the new routes and detect drift
- [x] 1.2 Add alias metadata/start models and `DaemonClient` operations with alias validation, path escaping, empty-body start, instance-ID validation, all-operation remote HTTP preflight, an actionable remote-HTTP warning, redirect refusal, and sanitised errors; verify fake-transport tests prove exact requests and no request on invalid input or redirect

## 2. Desktop start and authentication migration

- [x] 2.1 Replace the Swift/CLI alias starter with direct daemon alias API calls and remove its dependency on `SpinloopAliasResolver`; verify starter tests prove no CLI/process or local source/credential export and preserve bearer authentication and error redaction
- [x] 2.2 Update the menu controller and token provider so alias start does not discover or execute a CLI and token resolution does not parse Spinloop configuration; verify controller tests cover direct alias start, the actionable remote-HTTP warning, and unchanged instance refresh/stop behaviour

## 3. Cleanup and integration verification

- [x] 3.1 Remove obsolete resolver/process-based alias tests and update the README and macOS guide for daemon-local resolution, process-token authentication, remote HTTPS, and the absence of CLI-based alias derivation; verify no production alias path references the retired resolver
- [x] 3.2 Run the complete Swift build/test suite, parsed contract tests, bundle packaging checks, all-operation/redirect regression tests, and `./node_modules/.bin/openspec validate --all --strict`; verify all pass and record any pre-existing failures separately

## Workflow follow-up

- Review the follow-up change and archive it after the complete verification and delivery review.
- Keep the core `daemon-alias-resolution` change separate until its instance-aware fleet reconciliation and delivery checks pass.
