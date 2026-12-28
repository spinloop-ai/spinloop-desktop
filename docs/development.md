# Development

Implementation details, design decisions, and contribution workflow for Spinloop Desktop.

## Repository layout

- [`macos/`](../macos/) — the SwiftPM package for the macOS menu-bar app: sources, tests, packaging scripts, and the daemon contract vendored at `macos/Contracts/openapi.yaml`
- `openspec/` — OpenSpec specifications and proposed changes
- `docs/` — this documentation
- `since.yaml` — release configuration; `CHANGELOG.md` — release history

## Prerequisites

- Node.js 22.20 or later (OpenSpec tooling)
- A Swift toolchain (macOS app)

## Setup and validation

```sh
npm ci
npx openspec validate --all --strict
```

## macOS app

Build, test, and package from `macos/`:

```sh
cd macos
swift build
swift test
./Scripts/package-app.sh
```

The packaging script produces a menu-bar-only `.app` bundle (`LSUIElement=true`) with a Spinloop template icon. Tagged releases attach `SpinloopDesktop.app.zip`, a reproducible archive made with `python3 Scripts/archive-app.py`.

See the [macOS app guide](../macos/README.md) for architecture and behaviour details: daemon contract, configuration and launchd, status/metrics polling, alias controls, and logging.

## Specifications

This project uses OpenSpec. Any change that affects a spec or existing behaviour — features, bug fixes, API changes, configuration changes — needs an OpenSpec change. Before merging, archive the approved change so the specifications under `openspec/specs/` are updated.

## Releases

Use `since project release` to update `CHANGELOG.md` and create the version tag, then push the branch and tags. Tagged releases are built and published by GitHub Actions, which attaches `SpinloopDesktop.app.zip` to the GitHub release.
