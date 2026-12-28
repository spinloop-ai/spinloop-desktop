# Tasks

## 1. Launch construction and terminal selection

- [ ] 1.1 Add pure `HarnessLaunch` construction from instance and metrics data (running-only, model/served-name precedence, runner or `openai-compatible` provider, endpoint base URL with loopback and `/v1` defaults, positive context only, line-break rejection, shell quoting, `harness add … && harness open` chaining); verify core tests cover local, remote, missing-runner, missing-context, non-running, missing-port, and missing-model cases
- [ ] 1.2 Add pure terminal-program parsing and resolution (Settings override first, then `TERM_PROGRAM`, then `LC_TERMINAL`, then Terminal.app); verify core tests cover each source, the fallback, and invalid override values

## 2. Menu command and terminal launching

- [ ] 2.1 Add **Launch Harness** to each running, launchable engine's submenu section, with a snapshot flag so unchanged polls retain the menu; verify menu tests cover presence for running engines and absence for stopped, crashed, missing-port, and missing-model engines
- [ ] 2.2 Implement click-time revalidation, CLI discovery with bare-`spinloop` fallback, AppleScript generation for new Terminal.app and iTerm2 windows, and an injectable osascript runner that reports failures as sanitised menu errors; verify tests capture the generated scripts for both terminals and assert no launch when the engine is no longer running

## 3. Settings terminal program

- [ ] 3.1 Add the **Terminal program** field to Settings, store it under `spinloop.terminalProgram`, validate it before storing or applying anything, show an auto-detect placeholder when unset, and clear the override when the field is emptied; verify settings tests cover save, clear, placeholder, and invalid-value behaviour

## 4. Documentation and verification

- [ ] 4.1 Document **Launch Harness**, the endpoint-derived `harness add` launch, terminal detection, and the Settings override in `macos/README.md`; verify the documented behaviour matches the tests
- [ ] 4.2 Run the full Swift test suite and strict OpenSpec validation; verify all pass
