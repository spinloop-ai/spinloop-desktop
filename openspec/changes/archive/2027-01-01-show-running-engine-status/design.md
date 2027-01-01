# Design

## Context

`MenuSnapshot.runningCount` already counts only connected instances whose state is `running`. `rebuildMenu()` currently places **Show Metrics** first, while `makeMenuSnapshot()` gives an app-owned running daemon a **Daemon: running** lifecycle message. The live-update path allows running-count changes so the existing **Engines (N running)** title can update in place; a new conditional status item also needs a zero/non-zero structural guard.

## Decisions

- Insert one disabled status item immediately before **Show Metrics** when `runningCount` is greater than zero. Omit it otherwise, including when disconnected. A shared title helper returns **1 engine running** for one and **N engines running** for N greater than one, using the same count as the existing engine submenu title.
- Render the status icon with the `circle.fill` system symbol and a `systemGreen` palette at 12 points. Disable template rendering so AppKit preserves the green colour, and set `preferredImageVisibility` to `.visible` on macOS 27 and later, where menu images can otherwise be hidden.
- Map the app-owned daemon's `.running` process state to no lifecycle message. Preserve the starting, stopping, idle, and explicit-HTTP messages.
- Require the rendered and incoming snapshots to agree on whether `runningCount` is zero before using the live-update path. Appearance and removal therefore wait until all open menus close. Changes between positive counts update the existing status item and engine submenu titles in place.

## Risks / Trade-offs

- A private metadata tag identifies the status item independently of its changing title. Live updates replace the title and image accessibility description without replacing the item, so it remains stable while a menu is open.
- The icon relies on the `circle.fill` symbol available on the app's supported macOS versions. Menu tests render the image and compare its centre pixel with a directly drawn `systemGreen` control.
