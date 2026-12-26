# Proposal

## Why

The menu-bar app does not currently provide a standard place to identify the installed desktop app or inspect the connected daemon. An **About** screen will make the app version, project website, and daemon version available together without requiring users to inspect the bundle or daemon separately.

## What Changes

- Add an **About…** action to the desktop app's menu that opens a native About screen.
- Display the desktop app's own bundle version and a link to the Spinloop website (`spinloop.ai`).
- Stamp packaged bundles with the release tag version when built at an exact tag, and display `dev` for untagged development builds instead of the hard-coded `1.0` placeholder.
- When the configured daemon is connected and available, request `GET /v1/ping` and display the `version` field from its `PingResponse`; otherwise present an unavailable/unconnected state without blocking the rest of the About screen.
- Vendor the existing `/v1/ping` route and `PingResponse` schema from the Spinloop origin contract so the app remains contract-aligned.
- Reuse the existing daemon connection, authentication, transport-safety, and sanitised-error policies. Add focused client and UI coverage and update the macOS app documentation.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: add the About menu action and native screen, including desktop version behaviour (release tags or `dev`), website link, optional connected-daemon version behaviour, and the vendored ping contract.

## Impact

Affects the Swift AppKit menu/window code, app bundle version presentation, the daemon client and `/v1/ping` response handling, related tests, the vendored contract and its tests, bundle packaging/release metadata, and `macos/README.md`. The existing daemon ping API is vendored; no daemon implementation or engine lifecycle behaviour is being changed.
