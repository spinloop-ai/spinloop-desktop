# engine-log-viewer Specification

## Purpose

Lets a desktop user inspect the captured output of any daemon engine instance in a native window, including instances that have already stopped or crashed, without leaving the app or reading daemon files directly.

## Requirements

### Requirement: Log action is available for every identified instance
The application SHALL provide an enabled **View Logs…** action for every engine instance with a non-empty `instanceId`, regardless of whether its state is running, stopped, or crashed. An instance without a usable ID SHALL NOT receive a log action.

#### Scenario: All instance states have log controls
- **WHEN** the menu contains running, stopped, and crashed instances with IDs
- **THEN** each instance has an enabled **View Logs…** action

#### Scenario: Missing identity has no log control
- **WHEN** an instance has no non-blank `instanceId`
- **THEN** no **View Logs…** action is offered for that instance

### Requirement: A native window shows the bounded log and can refresh it
Selecting **View Logs…** SHALL open a native macOS window for the selected instance and display the bounded content returned by `GET /v1/engines/{instanceId}/logs`. A manual **Refresh** action SHALL fetch and display a new current tail while following is disabled; the window SHALL NOT poll in the background unless following is enabled.

#### Scenario: Stopped or crashed output opens in the window
- **WHEN** a user selects **View Logs…** for a stopped or crashed instance whose daemon response contains log content
- **THEN** a window titled for that instance opens and displays the returned content

#### Scenario: Refresh reads a new tail
- **WHEN** the user activates **Refresh** while following is disabled
- **THEN** another bounded log request is made and the window displays the new response without starting a polling task

### Requirement: Missing logs and failures are presented safely
When the daemon reports that no log exists, the window SHALL say so distinctly from an empty log. When a log request fails, the window SHALL show a sanitised diagnostic and SHALL NOT expose response bodies, credentials, credential-bearing URLs, or transport details. During following, either condition SHALL stop following and re-enable **Refresh**. The application SHALL NOT read the daemon's log file directly.

#### Scenario: Missing log is not an empty successful log
- **WHEN** the daemon response has `missing: true`
- **THEN** the window reports that no log exists rather than presenting an empty log as a successful read

#### Scenario: Missing log stops following
- **WHEN** a following response has `missing: true`
- **THEN** the window reports that no log exists, stops polling, and re-enables **Refresh**

#### Scenario: Failure details are withheld
- **WHEN** the daemon returns an error containing a secret or the transport fails
- **THEN** the window shows only a generic sanitised diagnostic and no secret, response body, URL, or transport detail

#### Scenario: Follow failure restores manual control
- **WHEN** an incremental log request fails while following is enabled
- **THEN** the window shows a sanitised diagnostic, stops polling, and re-enables **Refresh**

### Requirement: Log requests preserve daemon security policy
Log requests SHALL use the configured daemon token provider and the same daemon URL preflight, HTTPS requirement for non-loopback plain HTTP, and redirect refusal as the other daemon operations. They SHALL NOT bypass authentication or read a local log path supplied by the daemon.

#### Scenario: Remote plain HTTP is refused before transport
- **WHEN** the configured daemon URL uses non-loopback plain HTTP
- **THEN** the log request is rejected before any network I/O

#### Scenario: Instance identity is escaped
- **WHEN** an instance ID contains characters that are not URL-safe
- **THEN** the log request uses the escaped instance ID in the instance-scoped logs path and retains the configured bearer authentication

### Requirement: Follow Logs appends new output
The log window SHALL provide a **Follow Logs** checkbox with a visible checked state. Enabling it SHALL immediately scroll to the end and disable **Refresh**. While enabled, the window SHALL periodically request output after the last received offset, append new content, and scroll to the newest output.

#### Scenario: Enabling follow shows state and scrolls immediately
- **WHEN** the user enables **Follow Logs**
- **THEN** the checkbox shows its checked state, the view scrolls to the end without waiting for another response, and **Refresh** is disabled

#### Scenario: Incremental response extends the displayed log
- **GIVEN** an initial bounded response with content and a resume offset
- **WHEN** following is enabled and the daemon returns content appended after that offset
- **THEN** the request uses the previous offset, the new content is appended, the view scrolls to the end, and the next request uses the returned `nextOffset`

#### Scenario: Refresh is disabled while following
- **WHEN** following is enabled
- **THEN** **Refresh** is disabled and its action does not issue a request

#### Scenario: Refresh is restored when following stops
- **WHEN** following is disabled
- **THEN** **Refresh** is enabled

### Requirement: Follow rendering preserves existing content
Incremental responses SHALL append to the existing text storage without replacing its content or attributes. Empty responses SHALL NOT redraw or reset the text view.

#### Scenario: Empty response leaves the view untouched
- **GIVEN** displayed text with custom attributes and a scroll position
- **WHEN** a following response contains no new content
- **THEN** the text, attributes, and scroll position are unchanged and no redraw is triggered

#### Scenario: Incremental append preserves existing attributes
- **WHEN** a following response contains new content
- **THEN** only the new content is appended and the existing text and attributes remain unchanged

### Requirement: Log text rewraps at the current window width
The log window SHALL resize its text container with the scroll view's current content width so wrapping uses the latest width in both directions.

#### Scenario: Window resize recalculates wrapping
- **GIVEN** log text laid out at an initial window width
- **WHEN** the window becomes narrower or wider
- **THEN** the text container adopts the new content width and recalculates wrapping without replacing the log content

### Requirement: Following stops with its context
Following SHALL stop when toggled off, when another instance is selected, or when the window closes. Stopping SHALL cancel outstanding follow work and re-enable **Refresh**.

#### Scenario: User disables following
- **WHEN** the user turns off **Follow Logs**
- **THEN** no further follow requests are made and **Refresh** is enabled

#### Scenario: Another instance replaces the followed context
- **WHEN** another instance is selected while following is enabled
- **THEN** the old instance's follow task is cancelled, its late responses are ignored, and the new instance loads without following

#### Scenario: Window closes during following
- **WHEN** the log window closes while following is enabled
- **THEN** follow polling and outstanding follow work are cancelled

### Requirement: Stale offsets replace followed content
When the daemon marks an incremental response with `staleOffset: true`, the window SHALL replace the displayed content with that response and resume from its `nextOffset` rather than appending it.

#### Scenario: Truncated or replaced log is rebased
- **WHEN** a following response reports `staleOffset: true`
- **THEN** the window displays the response content as a new baseline and stores its `nextOffset` for the next request
