# Design

## Context

`MenuBarController` already compares menu-presentable snapshots and defers `removeAllItems()` while `isMenuOpen` is true. However, only the top-level `NSMenu` receives the controller as its delegate, and every close callback clears the same Boolean. A submenu close can therefore release the guard while the top-level menu is still open, allowing the next poll to destroy the visible submenu.

## Goals / Non-Goals

**Goals:**

- Preserve menu and submenu identity during periodic refreshes while any menu is open.
- Apply the latest pending snapshot after the final open menu closes.
- Keep the existing polling interval and daemon requests unchanged.

**Non-Goals:**

- No live structural rebuild of an open submenu.
- No changes to daemon APIs, authentication, engine actions, or window presentation.

## Decisions

### Track menu identity, not a single Boolean

Keep a set of object identities for menus that have received `menuWillOpen` but not yet `menuDidClose`. The redraw guard is active while that set is non-empty. A close callback removes only its own menu and schedules a flush; the flush runs only if no menus remain open at execution time. This handles both callback orders when a submenu and its parent close.

An alternative of counting callbacks is simpler but cannot distinguish duplicate or out-of-order events as reliably as identity tracking. A single Boolean remains insufficient because a child close must not clear the parent's state.

### Install the existing delegate on every owned submenu

Set the controller as the delegate of the Engines and Aliases `NSMenu` instances when they are built. These menus are newly created and have no other delegate to preserve. The top-level menu keeps its existing delegate assignment.

### Retain snapshot-based rendering

Continue comparing snapshots before rebuilding. While the set is non-empty, store the newest snapshot; when the last menu closes, render that snapshot once. Unchanged polls still leave all menu items untouched. This avoids both redundant reconstruction and repeated destructive redraws of an open submenu.

## Risks / Trade-offs

- **[Out-of-order AppKit callbacks]** A parent or child close may arrive after another menu opens → remove only the reported identity and check the set again on the main queue before flushing.
- **[Continuous metrics]** Every poll can produce a new snapshot → keep only the latest pending snapshot and rebuild once after close rather than queueing redraws.
- **[Delegate lifetime]** The controller owns the menus and is their delegate → use the existing controller lifetime and weak flush closure to avoid retaining it through queued work.

## Migration Plan

No persisted state or API migration is required. The next app build retains the current five-second polling and deferred presentation behaviour, with correct nested-menu tracking. Rollback restores the previous controller and tests.
