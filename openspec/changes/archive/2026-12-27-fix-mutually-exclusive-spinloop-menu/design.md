# Design

## Context

`MenuBarController.rebuildMenu()` unconditionally adds both lifecycle items, while `makeMenuSnapshot()` separately computes their enabled flags. The snapshot already participates in menu change detection, so lifecycle visibility must be represented there as well as in rendering.

## Goals / Non-Goals

**Goals:**
- Render exactly one lifecycle action for local UDS states and keep the rendered menu in sync with process-state changes.
- Preserve the existing explicit-HTTP disabled pair and all process ownership/confirmation rules.

**Non-Goals:**
- Changing the daemon state machine, APIs, or process lifecycle behavior.
- Redesigning disconnected or explicit-HTTP menu presentation beyond the lifecycle visibility fix.

## Decisions

- Replace the independent start/stop snapshot flags with one lifecycle presentation value containing item visibility and enabled state. Use that same value when rebuilding the menu so change detection and rendering share one source of truth.
- For UDS, map `.idle` to Start only; map `.starting`, `.running`, and `.stopping` to Stop only. Stop is enabled only for `.starting` and `.running`, matching current behavior.
- Keep explicit HTTP connections on the existing disabled Start/Stop pair. This is a separate safety presentation and does not affect local UDS lifecycle behavior.
- Pass the computed snapshot into `rebuildMenu()` for lifecycle rendering rather than reading process state again in a second implementation.

## Risks / Trade-offs

- A lifecycle state change must alter the snapshot or the menu will not rebuild. Include the complete lifecycle presentation in `MenuSnapshot` equality; existing refresh/action paths already request updates after state transitions.
- Explicit HTTP remains an intentional exception to one-visible-item behavior because its existing specification requires both local actions to remain disabled.
