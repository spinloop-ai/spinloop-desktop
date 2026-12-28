# Spinloop Desktop

Desktop companions for Spinloop, starting with a native macOS menu-bar app for local inference engine instances.

## macOS menu-bar app

The native app under [`macos/`](macos/) provides engine instance status and metrics, daemon-local alias controls, live log following, explicit config discovery for GUI and launchd processes, and safe start/stop controls. Alias resolution and engine credentials remain on the daemon.

```sh
cd macos
swift build
swift test
./Scripts/package-app.sh
open .build/release/SpinloopDesktop.app
```

### Follow engine logs

Choose **View Logs…** for an engine, then select the **Follow Logs** checkbox. The window immediately scrolls to the latest line, then appends new output once per second. **Refresh** stays available whenever following is off—no background polling unless you ask for it.

The app bundle is menu-bar-only (`LSUIElement=true`) and uses a Spinloop template icon. See the [macOS app guide](macos/README.md) for installation, launchd configuration, automatic daemon startup retries, status/metrics and log-following behaviour, and stop confirmation details.

## OpenSpec development

OpenSpec tooling requires Node.js 22.20 or later.

```sh
npm ci
npx openspec validate --all --strict
```

OpenSpec specifications and proposed changes live in `openspec/`. Release configuration is in `since.yaml`, and release history is in `CHANGELOG.md`.

## License

Apache-2.0. See `LICENSE`.
