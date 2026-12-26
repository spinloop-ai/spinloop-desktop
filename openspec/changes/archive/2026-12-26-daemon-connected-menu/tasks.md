# Tasks

## 1. Daemon client and contract

- [x] 1.1 Add ping and alias-list client operations with allow-listed models, including the daemon version for compatibility checks, and fail-closed defaults, and verify client tests cover routes, authentication, response decoding, and sanitised failures
- [x] 1.2 Add ping and alias-list paths and schemas to the vendored OpenAPI contract, and verify the parsed contract tests pass

## 2. Remove local alias parsing

- [x] 2.1 Remove `ConfigDocument` and `AliasStore` and adapt the remaining alias model to daemon entries, and verify tests prove local `config.json` aliases are never read while configuration-directory discovery still passes its tests

## 3. Connectivity and menu behaviour

- [x] 3.1 Add periodic ping polling and daemon alias/instance refresh with cancellation and generation checks, and verify tests cover disconnected, recovery, and shutdown states
- [x] 3.2 Hide aliases and **Stop All Engines…** while disconnected and disable other daemon-dependent actions without gating local lifecycle, Settings, or Quit, and verify menu tests cover each case

## 4. Documentation

- [x] 4.1 Update `macos/README.md` to describe daemon-reported aliases, ping polling, and disconnected menu behaviour, and verify the documented behaviour matches the implementation

## 5. Integration verification

- [x] 5.1 Run the Swift tests, contract tests, strict OpenSpec validation, and app packaging checks and verify they all pass

## Workflow follow-up

- Archive the approved change and sync the affected main specs before merging.
- Verify the core ping endpoint is deployed before enabling the desktop connection-gated behaviour.
