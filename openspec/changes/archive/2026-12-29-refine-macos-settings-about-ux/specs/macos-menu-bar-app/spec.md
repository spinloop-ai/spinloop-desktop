# Spec Delta

## ADDED Requirements

### Requirement: Settings connection groups
The Settings window SHALL group the Spinloop CLI path and configuration directory separately from the Unix socket path and daemon URL using clear native section labels.

#### Scenario: Related settings are grouped
- **WHEN** the Settings window is displayed
- **THEN** the CLI path and configuration directory appear in one labelled section and the socket path and daemon URL appear in another

#### Scenario: Existing settings remain available
- **WHEN** the Settings window is displayed
- **THEN** all four existing setting fields and their default placeholders remain available without adding credential fields

### Requirement: Settings layout and actions
The Settings window SHALL align labels with their fields and use consistent macOS margins, row spacing, section separation, and standard Cancel and Save button presentation.

#### Scenario: Settings use a consistent grid
- **WHEN** the Settings window is displayed
- **THEN** each label is aligned with its field and related rows and sections have consistent visual spacing

#### Scenario: Settings actions use native conventions
- **WHEN** the Settings window is displayed
- **THEN** Cancel and Save are presented as standard macOS buttons with Save as the default action and Cancel available as the escape action

### Requirement: Native settings toolbar and panes
The Settings window SHALL use a visible, noncustomizable native toolbar with one native segmented control containing full Spinloop and Daemon Connection labels, native active-item feedback, pane-specific window titles, and app-session restoration of the most recently viewed pane.

#### Scenario: Toolbar destinations switch content
- **WHEN** the user selects Spinloop or Daemon Connection in the toolbar
- **THEN** the corresponding fields are shown and the selected destination receives native active-item feedback in the single segmented control with both full labels visible

#### Scenario: All settings remain available
- **WHEN** either destination is selected
- **THEN** all four existing fields remain accessible across the two panes and Save and Cancel remain available

#### Scenario: Window title identifies the pane
- **WHEN** the user switches between Settings destinations
- **THEN** the window title identifies the visible pane

#### Scenario: Last pane is restored within the app session
- **WHEN** Settings is closed and reopened without relaunching the app
- **THEN** the most recently viewed pane is restored

#### Scenario: Relaunch does not persist UI destination
- **WHEN** the app process is relaunched
- **THEN** Settings opens with the initial Spinloop pane and no toolbar destination is persisted as a connection preference

#### Scenario: Focus and navigation order exclude hidden panes
- **WHEN** the user changes destinations or reopens Settings
- **THEN** focus and accessibility navigation order include only controls in the visible pane, falling back to that pane's first field when the remembered field is hidden

### Requirement: Settings drafts survive window re-presentation
Re-presenting an already visible Settings window SHALL preserve unsaved field edits, validation context, selected pane, and focus. Closing or cancelling Settings SHALL discard unsaved edits before a later reopening.

#### Scenario: Visible window is brought forward again
- **WHEN** the user invokes Settings while its window is already visible with unsaved edits
- **THEN** the same window comes forward without resetting fields, errors, pane selection, or focus

#### Scenario: Closed window reopens from persisted values
- **WHEN** the user cancels or closes Settings and later reopens it
- **THEN** unsaved edits and previous validation messages are cleared and fields are populated from persisted values and defaults

### Requirement: Settings validation reveals the offending field
When Settings validation fails, the application SHALL show a sanitised error and reveal and focus the field that requires correction, including when that field is in the nonselected pane.

#### Scenario: Invalid field is in the other pane
- **WHEN** Save fails because a field in the nonselected pane is invalid
- **THEN** the application selects that field's pane, moves focus to the field, and presents the sanitised validation error

### Requirement: Settings controls have accessible relationships
Settings fields SHALL expose their visible labels to assistive technology, toolbar destinations SHALL expose their selected state, and pane and validation changes SHALL be announced without unexpected focus changes.

#### Scenario: Labels and selection are available to assistive technology
- **WHEN** assistive technology focuses a Settings field or toolbar destination
- **THEN** it receives the control's accessible label and, for a destination, its selected state

#### Scenario: Pane and error changes are announced
- **WHEN** the visible pane or validation message changes
- **THEN** assistive technology receives the change and focus moves only when needed to correct an invalid field or follow the user's navigation action

### Requirement: Native application menu commands
While retaining its menu-bar-extra presentation, the application SHALL provide native App, Edit, View, and Window menus with About, Settings on Command–Comma, Quit, standard text editing and window commands, and menu equivalents for both Settings toolbar destinations.

#### Scenario: Settings keyboard command
- **WHEN** the user presses Command–Comma
- **THEN** Settings opens or the existing Settings window comes forward without creating a duplicate

#### Scenario: Standard editing commands
- **WHEN** the user invokes Cut, Copy, Paste, or Select All from the Edit menu while editing a native field
- **THEN** the command applies to the active field using standard macOS behavior

#### Scenario: Standard window commands
- **WHEN** the user invokes Close or Bring All to Front from the Window menu
- **THEN** the command applies to the app's native windows using standard macOS behavior

#### Scenario: Toolbar destinations have menu equivalents
- **WHEN** the user chooses either Settings destination from the View menu
- **THEN** the corresponding Settings pane is selected with the same behavior as its toolbar command

### Requirement: Application accessibility names roles and values
The status item, menu commands, metric charts, and native window controls SHALL expose accessible names, roles, values, and relationships. Metric charts SHALL include available current, range, trend, and gap information rather than only a visual drawing.

#### Scenario: Status item and menus are identifiable
- **WHEN** assistive technology focuses the status item or a menu command
- **THEN** it receives the control's accessible name, role, enabled state, and available keyboard equivalent

#### Scenario: Chart meaning is available without vision
- **WHEN** assistive technology focuses a metric chart
- **THEN** it receives the current value and available range, trend, and missing-sample information without converting missing values to zero

#### Scenario: Trend describes the latest valid movement
- **WHEN** metric history is non-monotonic or ends with missing samples
- **THEN** the chart summary describes direction between the latest two valid samples and reports the missing-sample count

### Requirement: Application keyboard and focus behavior
All native window and menu actions SHALL be reachable and operable with a keyboard alone, with logical focus order, visible focus, and no keyboard trap. Custom controls SHALL preserve standard editing, selection, and activation behavior.

#### Scenario: Keyboard user completes native window tasks
- **WHEN** a keyboard-only user navigates Settings, About, and Logs
- **THEN** every required field, destination, button, link, and log action is reachable and operable in a logical order

#### Scenario: Focus remains predictable
- **WHEN** a pane, window, or asynchronous status changes
- **THEN** focus follows the user's action or validation requirement and is never trapped or moved solely because of a background update

#### Scenario: Website activation is scoped to link focus
- **WHEN** About metadata has focus and the user presses Space
- **THEN** the website does not open, and standard activation opens it exactly once only when the link itself is focused

### Requirement: Application accessibility change announcements
Asynchronous connection, daemon version, metrics, log, and validation changes SHALL expose sanitised status updates to assistive technology without sensitive details or unexpected focus changes.

#### Scenario: Asynchronous status is announced safely
- **WHEN** daemon version, metrics, or log status changes
- **THEN** assistive technology receives the current sanitised status without credentials, response bodies, or transport details

#### Scenario: Unchanged polling is quiet
- **WHEN** a background poll produces no user-visible change
- **THEN** no repeated announcement or focus change occurs

#### Scenario: Daemon-controlled identifiers are excluded
- **WHEN** a daemon version or instance ID contains sensitive or malformed text
- **THEN** announcements use generic status messages and exclude that text

#### Scenario: Uptime alone is not a metrics update
- **WHEN** only an engine's uptime changes between polls
- **THEN** no metrics announcement occurs

#### Scenario: Disconnect does not announce stale engine state as current
- **WHEN** a stale metrics response is followed by a ping failure
- **THEN** the announcement reports disconnection without saying metrics are current, reporting a zero-engine update, or announcing an engine metrics update

#### Scenario: Menu snapshot delivery waits for active app and closed menu hierarchy
- **WHEN** menu snapshot status changes while the app is inactive or any main or status menu is open
- **THEN** delivery waits until the app is active and the entire menu hierarchy has closed, uses only the current rendered snapshot, and advances bookkeeping only after successful delivery

### Requirement: About information hierarchy
The About screen SHALL present Spinloop Desktop as the primary title with desktop version, daemon version, and website information in a secondary metadata hierarchy using native macOS typography and spacing.

#### Scenario: About metadata has a clear hierarchy
- **WHEN** the About screen is displayed
- **THEN** the application title is visually primary and the version and website rows are aligned beneath it with consistent spacing

#### Scenario: About retains its information and actions
- **WHEN** the About screen is displayed
- **THEN** the desktop version, daemon version or unavailable state, and actionable Spinloop website link remain visible

### Requirement: About website link presentation
The About screen SHALL present the Spinloop website as a native macOS link rather than a generic rounded button, with an accessible destination and keyboard activation.

#### Scenario: Website uses link styling
- **WHEN** the About screen is displayed
- **THEN** the website control uses link styling and remains actionable through the existing website URL

#### Scenario: Website exposes link semantics
- **WHEN** assistive technology or the keyboard activates the website control
- **THEN** it is exposed as a link to the Spinloop website and opens the same destination as pointer activation

### Requirement: About remains available for invalid configuration
The About screen SHALL open even when the daemon configuration is invalid, while preserving desktop metadata and the website and making no daemon request.

#### Scenario: Invalid configuration does not block About
- **WHEN** the user opens About with an invalid daemon configuration
- **THEN** the About screen shows the desktop version and website, marks the daemon version unavailable, and performs no ping or other daemon I/O

### Requirement: Native windows open centred
When Settings, About, or Logs is presented, the application SHALL centre the window on the screen before ordering it in front and making it key.

#### Scenario: All native windows are centred
- **WHEN** Settings, About, or Logs is presented
- **THEN** the window is centred before it is ordered in front and made key

## MODIFIED Requirements

### Requirement: Stable menu during daemon polling
The application SHALL continue polling the daemon. An unchanged poll SHALL NOT rebuild menu items or submenus. While any application or status menu is open, changed values in existing engine statistic items SHALL update in place without replacing those items or their submenu. Structural or other presentation changes SHALL be deferred until all open menus close, then rendered from the latest state. Daemon-version-only and alias-reference-only changes SHALL NOT rebuild menu identities.

#### Scenario: Unchanged poll preserves menu identity
- **WHEN** a successful poll returns the same aliases, instances, metrics, connection state, and visible messages as the previous render
- **THEN** the existing menu item and submenu instances are retained and no redundant menu reconstruction occurs

#### Scenario: Changed metrics do not close an open submenu
- **WHEN** new metrics arrive while an engine or alias submenu is open
- **THEN** the existing menu, submenu, item, and chart view instances are retained and their visible values and accessibility summaries update without waiting for the menu to close

#### Scenario: Closed menu renders changed state
- **WHEN** daemon data changes while no menu is open
- **THEN** the menu is rebuilt once with the latest state

#### Scenario: Version-only poll preserves identity and announces generically
- **WHEN** only the daemon version changes between polls
- **THEN** existing menu items and submenus are retained and a generic daemon-version announcement is delivered without exposing the version string

#### Scenario: Alias reference-only change is presentation-invisible
- **WHEN** only an alias's non-rendered reference changes between polls
- **THEN** existing alias menu items and submenus are retained and no announcement is delivered

### Requirement: Nested submenu lifecycle preserves stable polling
The application SHALL keep the redraw guard active while any top-level application menu, status menu, or submenu remains open and SHALL defer structural changes until all open menus close. Accessibility announcement delivery SHALL use the same complete hierarchy guard.

#### Scenario: Engines submenu closes before top-level menu
- **WHEN** the Engines submenu closes while the top-level menu remains open and new metrics arrive
- **THEN** the existing instances are retained and live values continue updating until the top-level menu closes

#### Scenario: Structural changes wait until all menus close
- **WHEN** engine rows, aliases, connection state, or other menu structure change while a menu or submenu is open
- **THEN** the existing structure remains intact and the latest structural presentation is applied after all open menus close

#### Scenario: Application and status hierarchies share announcement guard
- **WHEN** status changes while either NSApp.mainMenu or the status menu hierarchy is open
- **THEN** announcement delivery waits until the entire relevant hierarchy has closed and uses only the current rendered snapshot

### Requirement: Engine submenu presents inline metrics charts
For each engine, the submenu SHALL present available current gauges and retained-history sparklines for CPU, memory, GPU, speed, and prompt. Rows with neither current nor non-nil history data SHALL be omitted. Supplementary text SHALL appear only when available, without duplicating chart-backed resources. Partial gaps SHALL never become zero.

#### Scenario: Current values and retained history are shown
- **WHEN** metrics contain current figures, retained history, and a named GPU
- **THEN** the engine entry shows available gauges, sparklines, and supplementary values without a duplicate named-GPU text row

#### Scenario: Missing metrics do not become zero
- **WHEN** a chart row has no current value and no non-nil history samples, or a supplementary value is unavailable
- **THEN** the corresponding row is omitted rather than shown as zero or a dead unavailable row
- **AND** when only some values or samples are missing
- **THEN** the remaining values stay unavailable or gaps, never zero

#### Scenario: Stopped engine retains its history
- **WHEN** a stopped engine has no current resource figures but supplies retained history
- **THEN** history rows remain visible and rows without current or historical data are omitted

### Requirement: Chart panels preserve native menu material
Chart views SHALL NOT paint an opaque background over the menu’s native material, and their labels, gauges, and sparklines SHALL remain visible.

#### Scenario: Native glass remains visible behind charts
- **WHEN** a chart view draws within a menu with translucent native material
- **THEN** untouched pixels remain transparent so the native material shows through while the chart content remains visible
