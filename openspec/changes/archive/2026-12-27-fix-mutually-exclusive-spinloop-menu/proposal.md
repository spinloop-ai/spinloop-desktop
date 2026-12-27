# Proposal

## Why

The menu-bar app currently presents both **Start Spinloop** and **Stop Spinloop** even though only one local lifecycle action can apply at a time. This makes the menu misleading when the app-owned daemon is running.

## What Changes

- Show **Stop Spinloop** instead of **Start Spinloop** while the app-owned daemon is starting, running, or stopping.
- Show **Start Spinloop** instead of **Stop Spinloop** when the app-owned daemon is idle.
- Preserve the existing confirmation, ownership, and explicit-HTTP-URL safety behaviour.
- Add regression coverage for the mutually exclusive menu items.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `desktop-daemon`: define lifecycle menu visibility from the app-owned daemon running state.

## Impact

Affects the macOS menu-bar lifecycle items and their tests. No daemon API or process-management behaviour changes.
