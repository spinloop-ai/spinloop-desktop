# Spinloop Desktop

Desktop companions for [Spinloop](https://spinloop.ai), starting with a native macOS menu-bar app for your local inference engines.

## Why you'd want it

Spinloop engines are controlled from the terminal today. Spinloop Desktop puts them in your menu bar, so you can see what's running and stay in control without memorising commands or keeping a shell open.

- **At-a-glance status** — see which engines are running, with live CPU, memory, GPU, generation-speed, and prompt gauges, plus sparklines when history is available. **Show Metrics** opens a window that keeps the machine charts and every running engine's figures on screen. A green status item shows the current count as **1 engine running** or **N engines running** immediately above it.
- **Start and stop from the menu bar** — launch engines from your existing Spinloop aliases, stop individual instances, or stop all engines behind a confirmation. **Stop Spinloop** always asks for confirmation, and **Quit** also asks when engines are running.
- **Logs on demand** — view the recent log tail for any instance in a native window, or follow logs live as new output arrives.
- **Safe with your setup** — connects to your existing Spinloop daemon over a local socket or HTTP(S). It starts its own daemon only when none is running and never stops daemons or engines it doesn't own. Aliases, credentials, and configuration stay on the daemon.

Missing values are shown as unavailable and outdated data is labelled stale, never passed off as current.

## Get it

### Download for macOS

Download `SpinloopDesktop.app.zip` from the [latest release](https://github.com/spinloop-ai/spinloop-desktop/releases/latest), unzip it, and open `SpinloopDesktop.app`. The app lives in your menu bar.

You'll need a Mac and an existing [Spinloop](https://spinloop.ai) installation. On first launch the app connects to your local daemon automatically; use **Settings…** to point it at a different socket or a remote daemon URL.

### Build from source

```sh
cd macos
swift build
swift test
./Scripts/package-app.sh
open .build/release/SpinloopDesktop.app
```

## Documentation

- [macOS app guide](macos/README.md) — installation, settings, daemon connection, and behaviour in detail
- [Development](docs/development.md) — building, testing, specifications, and releases

## License

Apache-2.0. See [LICENSE](LICENSE).
