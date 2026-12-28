# Design

## Context

`LogWindowController` currently has one cancellable load task and a generation counter for manual, full-tail requests. `LogsResponse` already exposes `nextOffset` and `staleOffset`, and the vendored daemon contract already accepts an `offset` query parameter, but `DaemonClient` cannot send it. See `proposal.md` for motivation and the spec delta for required behaviour.

## Goals / Non-Goals

**Goals:**

- Keep UI work on the main actor and ensure only one follow request is in flight.
- Preserve existing `DaemonClient` conformers and manual log loading while adding incremental requests.
- Make cancellation and stale responses unable to mutate a newer instance's window.
- Use the existing authentication, URL preflight, redirect refusal, and sanitised error paths.

**Non-Goals:**

- No daemon contract, endpoint, dependency, or credential-handling changes.
- No direct log-file access, new retention/truncation policy, or automatic following by default.
- No background polling while the follow toggle is off.

## Decisions

### Add an offset overload without breaking existing clients

Keep `logs(instanceId:)` for initial and manual loads. Add `logs(instanceId:offset:)` with a default protocol implementation that throws `logsOperationUnsupported`, preserving source compatibility for existing conformers. `URLSessionDaemonClient` will implement the overload, reject negative offsets before transport, and pass `offset` as a URL query item through the existing request pipeline.

Changing the existing protocol requirement would break conformers. Repeatedly downloading the full tail would avoid the API addition but waste bandwidth and make append versus replacement handling less precise.

### Use one sequential follow task and explicit cursor state

Keep manual `loadTask` separate from `followTask`. The follow task will sleep for an injectable interval (one second by default), then perform one request and await it before the next iteration. The controller will retain the latest `nextOffset` and whether the displayed text is a valid append baseline. A missing cursor causes a full request to establish a new baseline.

The existing generation counter will be advanced whenever loading or following context changes, so cancellation-resistant clients cannot apply late responses. A sequential task is preferred over a timer or concurrent requests because slow daemon responses must not create overlapping polls.

### Render appends, replacements, and control state centrally

Normal incremental responses append an attributed string directly to `NSTextStorage`, preserving the existing text and attributes. Empty responses leave the text storage untouched. Full responses and `staleOffset` responses replace the text only when the content differs. Store the returned cursor after every successful non-missing response.

Enabling follow immediately scrolls to the end; subsequent non-empty appends and replacements scroll after ensuring text layout. Use an injectable scroll observer for deterministic tests and verify the real text view's visible rectangle as well.

Size the document text view to track the scroll view's clip width with width autoresizing and vertical resizability. Disable horizontal resizing so the text container rewraps at the current width instead of retaining its initial width, and preserve the existing text storage during window resizes.

Create **Follow Logs** as a checkbox beside **Refresh**, with a visible checked and unchecked state. A single control-update path will set the checkbox state and disable **Refresh** while following. The programmatic `refresh()` method will also guard against following, so disabling the button is not the only enforcement.

### Stop cleanly on lifecycle changes and unsafe baselines

Turning follow off, selecting an instance, or receiving `windowWillClose` will cancel the follow task, invalidate its generation, and restore **Refresh**. Starting a manual load or follow session cancels the incompatible outstanding task.

A missing log or request failure during following will stop the task, clear the append baseline and cursor, show the existing distinct or sanitised message, and re-enable **Refresh**. This is preferred over hidden retries that could append later output to an error or missing-log message. A subsequent follow attempt can establish a fresh baseline.

## Risks / Trade-offs

- [A long follow session can grow the text view without bound] → Preserve all followed output rather than silently dropping it; any future retention limit needs separately specified behaviour.
- [Existing custom clients do not implement incremental logs] → The default overload fails closed with the existing sanitised unsupported-operation error; the built-in client and test fake will implement offsets.
- [AppKit scrolling and real time make tests flaky] → Inject the polling interval and scroll observer, and verify request cursors, control state, visible rectangles, preserved attributes, and cancellation deterministically.

## Migration Plan

No data or configuration migration is required. Follow is off by default, so existing behaviour is unchanged until the user opts in. Rolling back the app simply removes the new control; the daemon contract remains unchanged.
