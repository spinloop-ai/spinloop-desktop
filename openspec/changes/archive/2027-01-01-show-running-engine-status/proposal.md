# Proposal

## Why

The menu currently reports the daemon process state even though the useful running indicator is engine state. A daemon can be running with no engines, and engines can run on an existing or remote daemon. The redundant **Daemon: running** row also pushes **Show Metrics** down.

## What Changes

- Remove **Daemon: running** while preserving the **Daemon: starting** and **Daemon: stopping** messages.
- Show one disabled status item with a green circle icon immediately above **Show Metrics** when a ping-verified daemon reports at least one running engine. Its title is **1 engine running** for one engine and **N engines running** for N greater than one. Hide it when no engines are running or the daemon is disconnected.
- Keep **Show Metrics** as the first item when the status is absent, followed by its existing separator. The status item and **Engines (N running)** submenu use the same count.
- Update the count in place between positive values. Defer status-item appearance and removal until all open menus close.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `macos-menu-bar-app`: replace the daemon-running message with an engine-running status item and update the **Show Metrics** placement rules.

## Impact

Changes the Swift AppKit menu controller, its tests, and the menu documentation. No daemon endpoint, contract, credential handling, process ownership, or Settings behavior changes.
