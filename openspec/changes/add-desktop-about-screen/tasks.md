# Tasks

## 1. Ping contract and daemon client

- [ ] 1.1 Vendor only the `daemon` tag, `/v1/ping` path, and `PingResponse` schema from `origin/feat/daemon-connected-menu` into `macos/Contracts/openapi.yaml`; verify `swift test --filter ContractTests` passes and the diff contains no unrelated alias-list additions
- [ ] 1.2 Add the Codable ping response and `DaemonClient.ping()` through the existing authenticated GET pipeline; verify core client tests cover the exact route, `status`/`version` decoding, authentication, sanitised failures, and remote-HTTP preflight
- [ ] 1.3 Update the fake daemon client and other protocol conformers for the new ping requirement; verify the affected core and app test targets compile and pass

## 2. About screen and menu integration

- [ ] 2.1 Add a persistent native About window controller with injectable version, client, window, and link openers; verify About window tests cover immediate app version/link presentation, successful ping, unavailable and malformed responses, sanitised failures, and stale-request cancellation
- [ ] 2.2 Add the **About…** menu action and keep the About controller on the current valid daemon client when Settings changes the connection; verify menu tests cover opening the screen and no ping through a fallback client after invalid configuration
- [ ] 2.3 Add the bundle-version provider and change the development template short version to `dev`; verify app tests cover reading the bundle version and showing `dev` rather than the old `1.0` placeholder

## 3. Version packaging and documentation

- [ ] 3.1 Update `macos/Scripts/package-app.sh` to write the exact HEAD tag without `v`, or `dev` when no exact tag exists, with an explicit version override for deterministic checks; verify tagged and untagged package inspections show the expected `CFBundleShortVersionString`
- [ ] 3.2 Update `macos/README.md` with the About action, Spinloop link, on-demand daemon version/unavailable state, and tag-versus-`dev` version behaviour; verify the documentation matches the implemented behaviour

## 4. Integration verification

- [ ] 4.1 Run `make build`, `make test`, `make contract-test`, `make validate`, and package/bundle checks; verify the Swift build and tests pass, strict OpenSpec validation passes, and the packaged app retains `LSUIElement=true`

## Workflow follow-up

- Archive `add-desktop-about-screen` after implementation and review so the main `macos-menu-bar-app` specification is updated.
- Create a draft pull request after local verification and check its CI status.
