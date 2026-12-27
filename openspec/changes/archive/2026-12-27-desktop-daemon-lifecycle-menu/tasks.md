# Tasks

## 1. Daemon lifecycle and connection gating

- [x] 1.1 Implement explicit-URL precedence, read-only existing-UDS connection, owned UDS start only when the socket is absent, and connection-gated refresh/actions in the desktop controller; verify tests cover remote/loopback URLs, existing and missing sockets, neutral initial state, and no premature daemon requests
- [x] 1.2 Preserve owned-child-only shutdown and disable local lifecycle actions for explicit URLs; verify process/controller tests cover app quit, existing or remote daemons, and explicit-URL controls
- [x] 1.3 Document the launch and remote-daemon lifecycle in `macos/README.md`; verify the documented behaviour matches the lifecycle tests

## 2. Connected menu submenus

- [x] 2.1 Build **Engines (N running)** and **Aliases** submenus, move **Stop All Engines…** and **Reload Aliases** into their relevant submenus, and hide daemon submenus while disconnected; verify menu tests inspect submenu contents, running counts, command placement, and recovery
- [x] 2.2 Update the menu documentation in `macos/README.md`; verify the documented hierarchy and disconnected behaviour match the menu tests

## 3. Inline metrics gauges and sparklines

- [x] 3.1 Decode retained metrics history and add pure presentation plus AppKit inline chart items for current gauges and available CPU, memory, GPU, speed, and prompt series; verify tests cover decoding, missing values, stopped-engine history, and chart menu items
- [x] 3.2 Update metrics documentation and contract coverage as needed; verify contract tests and `macos/README.md` match the existing daemon history contract

## 4. Integration verification

- [x] 4.1 Run the full Swift test suite, contract tests, strict OpenSpec validation, app packaging/bundle checks, and documentation checks; verify all pass

## Workflow follow-up

- Commit and push the verified implementation branch.
