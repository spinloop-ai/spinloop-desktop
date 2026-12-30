import AppKit
import SpinloopDesktopCore

public enum SettingsDestination: Int, Sendable {
    case spinloop = 0
    case daemonConnection = 1

    public var title: String {
        switch self {
        case .spinloop: return "Spinloop"
        case .daemonConnection: return "Daemon Connection"
        }
    }

    init(index: Int) {
        self = index == 1 ? .daemonConnection : .spinloop
    }
}

@MainActor
public final class SettingsWindowController: NSObject, NSToolbarDelegate, NSWindowDelegate, NSTextFieldDelegate {
    public private(set) var window: NSWindow?
    public private(set) var cliPathField: NSTextField?
    public private(set) var configurationDirectoryField: NSTextField?
    public private(set) var socketPathField: NSTextField?
    public private(set) var daemonURLField: NSTextField?
    public private(set) var terminalProgramField: NSTextField?
    public private(set) var cancelButton: NSButton?
    public private(set) var saveButton: NSButton?
    public private(set) var toolbar: NSToolbar?
    /// Mirrors the visible segmented control for compatibility with the original
    /// toolbar-group API. This group is not inserted into the toolbar.
    public private(set) var destinationToolbarGroup: NSToolbarItemGroup?
    public private(set) var destinationToolbarItem: NSToolbarItem?
    public private(set) var destinationSegmentedControl: NSSegmentedControl?
    public private(set) var spinloopPane: NSView?
    public private(set) var daemonPane: NSView?
    public private(set) var errorField: NSTextField?
    public private(set) var errorMessage: String?

    private let defaults: UserDefaults
    private let environment: [String: String]
    private let apply: (DaemonConnectionSettings) throws -> Void
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private let cliDiscovery: ([String: String]) -> String?
    private let announce: (String) -> Void
    private let destinationToolbarIdentifier = NSToolbarItem.Identifier("destination")
    private var selectedDestination: SettingsDestination = .spinloop
    private weak var lastFocusedField: NSTextField?
    private var daemonURLEdited = false
    private var isPopulatingFields = false

    public convenience init(
        defaults: UserDefaults,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        apply: @escaping (DaemonConnectionSettings) throws -> Void,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        cliDiscovery: (([String: String]) -> String?)? = nil
    ) {
        self.init(
            defaults: defaults,
            environment: environment,
            apply: apply,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            cliDiscovery: cliDiscovery,
            announce: nil
        )
    }

    public init(
        defaults: UserDefaults,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        apply: @escaping (DaemonConnectionSettings) throws -> Void,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        cliDiscovery: (([String: String]) -> String?)? = nil,
        announce: ((String) -> Void)?
    ) {
        self.defaults = defaults
        self.environment = environment
        self.apply = apply
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.cliDiscovery = cliDiscovery ?? { CLIDiscovery.discover(environment: $0) }
        self.announce = announce ?? WindowLayout.announce
        super.init()
    }

    public func show() {
        show(destination: nil)
    }

    public func show(destination: SettingsDestination?) {
        let isVisible = window?.isVisible == true
        if let destination {
            selectDestination(destination, announceChange: true)
        }
        if window == nil {
            createWindow()
        }
        if !isVisible {
            populateFields()
            errorMessage = nil
            errorField?.stringValue = ""
        }
        if let window {
            if let openWindow {
                openWindow(window)
            } else {
                windowPresentation.present(window)
            }
            if !isVisible {
                let field: NSTextField?
                if let destination {
                    field = defaultField(for: destination)
                } else if let lastFocusedField, fieldDestination(lastFocusedField) == selectedDestination {
                    field = lastFocusedField
                } else {
                    field = defaultField(for: selectedDestination)
                }
                window.makeFirstResponder(field)
            }
        }
    }

    public func windowWillClose(_ notification: Notification) {
        guard let responder = window?.firstResponder else { return }
        for field in [cliPathField, configurationDirectoryField, socketPathField, daemonURLField, terminalProgramField] {
            if responder === field || field?.currentEditor() === responder {
                lastFocusedField = field
                break
            }
        }
    }

    private func defaultField(for destination: SettingsDestination) -> NSTextField? {
        switch destination {
        case .spinloop: return cliPathField
        case .daemonConnection: return socketPathField
        }
    }

    private func focusDefaultField(for destination: SettingsDestination) {
        window?.makeFirstResponder(defaultField(for: destination))
    }

    private func fieldDestination(_ field: NSTextField?) -> SettingsDestination? {
        if field === cliPathField || field === configurationDirectoryField || field === terminalProgramField {
            return .spinloop
        }
        if field === socketPathField || field === daemonURLField {
            return .daemonConnection
        }
        return nil
    }

    private func responderBelongs(to destination: SettingsDestination) -> Bool {
        guard let responder = window?.firstResponder else { return false }
        let fields: [NSTextField?] = destination == .spinloop
            ? [cliPathField, configurationDirectoryField, terminalProgramField]
            : [socketPathField, daemonURLField]
        return fields.contains { field in
            guard let field else { return false }
            return responder === field || field.currentEditor() === responder
        }
    }

    /// Validates and saves only the four non-credential connection settings
    /// plus the terminal-program override. A false result leaves the window
    /// open with a sanitised inline error.
    @discardableResult
    public func save() -> Bool {
        // Validate the terminal override before storing or applying
        // anything, so an invalid value changes nothing.
        if case .invalid(let message) = TerminalProgram.parseOverride(terminalProgramField?.stringValue) {
            errorMessage = message
            errorField?.stringValue = message
            return false
        }
        let settings = DaemonConnectionSettings(
            cliPath: Self.normalized(cliPathField?.stringValue),
            configurationDirectory: Self.normalized(configurationDirectoryField?.stringValue),
            socketPath: Self.normalized(socketPathField?.stringValue),
            daemonURL: Self.normalized(daemonURLField?.stringValue)
        )
        let hasDaemonURLPreference = defaults.object(forKey: AppSettings.daemonURLKey) != nil || daemonURLEdited
        let effectiveDaemonURL = hasDaemonURLPreference || settings.daemonURL != nil
            ? settings.daemonURL
            : Self.normalized(environment["SPINLOOP_DAEMON_URL"])
        let settingsToApply = DaemonConnectionSettings(
            cliPath: settings.cliPath,
            configurationDirectory: settings.configurationDirectory,
            socketPath: settings.socketPath,
            daemonURL: hasDaemonURLPreference && settings.daemonURL == nil ? "" : effectiveDaemonURL
        )
        do {
            _ = try DaemonConnectionResolver.resolve(settings: settingsToApply, environment: environment)
            try apply(settingsToApply)
            store(settings.cliPath, forKey: AppSettings.cliPathKey)
            store(settings.configurationDirectory, forKey: AppSettings.configDirectoryKey)
            store(settings.socketPath, forKey: AppSettings.socketPathKey)
            store(settings.daemonURL, forKey: AppSettings.daemonURLKey, explicitEmpty: daemonURLEdited)
            daemonURLEdited = false
            storeTerminalProgram(terminalProgramField?.stringValue)
            errorMessage = nil
            errorField?.stringValue = ""
            window?.close()
            return true
        } catch {
            errorMessage = Self.sanitisedError(error)
            errorField?.stringValue = errorMessage ?? "Invalid settings."
            revealValidationField(for: error)
            announce(errorMessage ?? "Invalid settings.")
            return false
        }
    }

    @objc private func saveItem(_ sender: NSButton) {
        _ = save()
    }

    @objc private func cancelItem(_ sender: NSButton) {
        window?.close()
    }

    @objc func destinationToolbarItemChanged(_ sender: Any) {
        let selectedIndex: Int
        if let segmentedControl = sender as? NSSegmentedControl {
            selectedIndex = segmentedControl.selectedSegment
        } else {
            selectedIndex = destinationToolbarGroup?.selectedIndex ?? 0
        }
        selectDestination(
            SettingsDestination(index: selectedIndex),
            announceChange: true
        )
    }

    private func selectDestination(
        _ destination: SettingsDestination,
        announceChange: Bool = false
    ) {
        let previous = selectedDestination
        let changed = previous != destination
        let shouldMoveFocus = changed && window?.isVisible == true && responderBelongs(to: previous)
        selectedDestination = destination
        let spinloopSelected = destination == .spinloop
        spinloopPane?.isHidden = !spinloopSelected
        daemonPane?.isHidden = spinloopSelected
        window?.title = destination.title
        destinationToolbarGroup?.setSelected(spinloopSelected, at: 0)
        destinationToolbarGroup?.setSelected(!spinloopSelected, at: 1)
        destinationSegmentedControl?.setSelected(spinloopSelected, forSegment: 0)
        destinationSegmentedControl?.setSelected(!spinloopSelected, forSegment: 1)
        destinationSegmentedControl?.selectedSegment = destination.rawValue
        updatePaneAccessibilityOrder()
        if shouldMoveFocus {
            focusDefaultField(for: destination)
        }
        if announceChange && changed {
            announce("\(destination.title) settings")
        }
    }

    private func updatePaneAccessibilityOrder() {
        guard let host = spinloopPane?.superview else { return }
        let visiblePane = selectedDestination == .spinloop ? spinloopPane : daemonPane
        if let visiblePane {
            host.setAccessibilityChildrenInNavigationOrder([visiblePane])
        }
    }

    private func makePane(sectionTitle: String, rows: [NSStackView]) -> NSView {
        let pane = NSView(frame: .zero)
        pane.translatesAutoresizingMaskIntoConstraints = false
        let content = WindowLayout.verticalStack(spacing: 12)
        WindowLayout.addArrangedSubview(WindowLayout.sectionLabel(sectionTitle), to: content)
        for row in rows {
            WindowLayout.addArrangedSubview(row, to: content)
        }
        pane.addSubview(content)
        WindowLayout.pinTopLeadingTrailing(content, to: pane)
        content.bottomAnchor.constraint(
            lessThanOrEqualTo: pane.bottomAnchor,
            constant: -WindowLayout.margin
        ).isActive = true
        return pane
    }

    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [destinationToolbarIdentifier]
    }

    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [destinationToolbarIdentifier]
    }

    public func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == destinationToolbarIdentifier else { return nil }
        let compatibilityGroup = NSToolbarItemGroup(
            itemIdentifier: itemIdentifier,
            titles: ["Spinloop", "Daemon Connection"],
            selectionMode: .selectOne,
            labels: nil,
            target: self,
            action: #selector(destinationToolbarItemChanged(_:))
        )
        compatibilityGroup.controlRepresentation = .expanded
        compatibilityGroup.paletteLabel = "Settings"
        compatibilityGroup.setSelected(selectedDestination == .spinloop, at: 0)
        compatibilityGroup.setSelected(selectedDestination == .daemonConnection, at: 1)
        destinationToolbarGroup = compatibilityGroup

        let segmentedControl = NSSegmentedControl(frame: .zero)
        segmentedControl.segmentCount = 2
        segmentedControl.setLabel("Spinloop", forSegment: 0)
        segmentedControl.setLabel("Daemon Connection", forSegment: 1)
        segmentedControl.segmentStyle = .rounded
        segmentedControl.trackingMode = .selectOne
        segmentedControl.selectedSegment = selectedDestination.rawValue
        segmentedControl.target = self
        segmentedControl.action = #selector(destinationToolbarItemChanged(_:))
        segmentedControl.setAccessibilityLabel("Settings")
        segmentedControl.setAccessibilityHelp("Choose a Settings pane")

        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.paletteLabel = "Settings"
        item.view = segmentedControl
        destinationToolbarItem = item
        destinationSegmentedControl = segmentedControl
        return item
    }

    private func createWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 300),
            styleMask: [.titled, .closable, .unifiedTitleAndToolbar],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.toolbarStyle = .preference
        let contentView = window.contentView!

        let cliPathField = NSTextField(frame: .zero)
        let configurationDirectoryField = NSTextField(frame: .zero)
        let socketPathField = NSTextField(frame: .zero)
        let daemonURLField = NSTextField(frame: .zero)
        let terminalProgramField = NSTextField(frame: .zero)
        for field in [cliPathField, configurationDirectoryField, socketPathField, daemonURLField, terminalProgramField] {
            field.isBezeled = true
            field.drawsBackground = true
            field.font = .systemFont(ofSize: 13)
        }

        let cliRow = WindowLayout.row(
            labelText: "Spinloop CLI path",
            control: cliPathField,
            labelWidth: 180
        )
        let configurationRow = WindowLayout.row(
            labelText: "Configuration directory",
            control: configurationDirectoryField,
            labelWidth: 180
        )
        let terminalRow = WindowLayout.row(
            labelText: "Terminal program",
            control: terminalProgramField,
            labelWidth: 180
        )
        let socketRow = WindowLayout.row(
            labelText: "Unix socket path",
            control: socketPathField,
            labelWidth: 180
        )
        let daemonURLRow = WindowLayout.row(
            labelText: "Daemon URL (optional)",
            control: daemonURLField,
            labelWidth: 180
        )
        let spinloopPane = makePane(
            sectionTitle: "Spinloop",
            rows: [cliRow, configurationRow, terminalRow]
        )
        let daemonPane = makePane(
            sectionTitle: "Daemon Connection",
            rows: [socketRow, daemonURLRow]
        )

        let contentHost = NSView()
        contentHost.translatesAutoresizingMaskIntoConstraints = false
        contentHost.heightAnchor.constraint(equalToConstant: 140).isActive = true
        contentHost.addSubview(spinloopPane)
        contentHost.addSubview(daemonPane)
        WindowLayout.pinAllEdges(spinloopPane, to: contentHost)
        WindowLayout.pinAllEdges(daemonPane, to: contentHost)

        let error = WindowLayout.label("")
        error.maximumNumberOfLines = 2
        error.setAccessibilityIdentifier("settings-error")
        error.setAccessibilityHelp("Settings validation error")
        error.textColor = .systemRed
        error.setContentHuggingPriority(.required, for: .vertical)

        let details = WindowLayout.verticalStack()
        WindowLayout.addArrangedSubview(contentHost, to: details)
        details.setCustomSpacing(16, after: contentHost)
        WindowLayout.addArrangedSubview(error, to: details)
        contentView.addSubview(details)
        WindowLayout.pinTopLeadingTrailing(details, to: contentView)
        details.bottomAnchor.constraint(
            lessThanOrEqualTo: contentView.bottomAnchor,
            constant: -84
        ).isActive = true

        let cancel = NSButton(frame: .zero)
        cancel.title = "Cancel"
        cancel.bezelStyle = .rounded
        cancel.target = self
        cancel.action = #selector(cancelItem(_:))
        cancel.keyEquivalent = "\u{1B}"
        cancel.translatesAutoresizingMaskIntoConstraints = false

        let save = NSButton(frame: .zero)
        save.title = "Save"
        save.bezelStyle = .rounded
        save.target = self
        save.action = #selector(saveItem(_:))
        save.keyEquivalent = "\r"
        save.translatesAutoresizingMaskIntoConstraints = false

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = WindowLayout.horizontalStack()
        buttons.addArrangedSubview(spacer)
        buttons.addArrangedSubview(cancel)
        buttons.addArrangedSubview(save)
        contentView.addSubview(buttons)
        details.setAccessibilityChildrenInNavigationOrder([contentHost, error])
        buttons.setAccessibilityChildrenInNavigationOrder([cancel, save])
        contentView.setAccessibilityChildrenInNavigationOrder([details, buttons])
        WindowLayout.pinBottomLeadingTrailing(buttons, to: contentView)
        window.defaultButtonCell = save.cell as? NSButtonCell

        self.cliPathField = cliPathField
        self.configurationDirectoryField = configurationDirectoryField
        self.socketPathField = socketPathField
        self.daemonURLField = daemonURLField
        self.terminalProgramField = terminalProgramField
        daemonURLField.delegate = self
        self.cancelButton = cancel
        self.saveButton = save
        self.spinloopPane = spinloopPane
        self.daemonPane = daemonPane
        errorField = error
        self.window = window

        let toolbar = NSToolbar(identifier: "SpinloopSettings")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconAndLabel
        if #available(macOS 15.0, *) {
            toolbar.allowsDisplayModeCustomization = false
        }
        toolbar.centeredItemIdentifiers = [destinationToolbarIdentifier]
        self.toolbar = toolbar
        window.toolbar = toolbar
        selectDestination(selectedDestination)
    }

    private func populateFields() {
        isPopulatingFields = true
        daemonURLEdited = false
        defer { isPopulatingFields = false }
        let cliPath = defaults.string(forKey: AppSettings.cliPathKey)
        let configurationDirectory = defaults.string(forKey: AppSettings.configDirectoryKey)
        let socketPath = defaults.string(forKey: AppSettings.socketPathKey)
        let hasDaemonURLPreference = defaults.object(forKey: AppSettings.daemonURLKey) != nil
        let storedDaemonURL = hasDaemonURLPreference ? defaults.string(forKey: AppSettings.daemonURLKey) : nil
        let environmentDaemonURL = environment["SPINLOOP_DAEMON_URL"]
        let effectiveDaemonURL = hasDaemonURLPreference ? storedDaemonURL : environmentDaemonURL
        let resolved = try? DaemonConnectionResolver.resolve(
            settings: DaemonConnectionSettings(
                cliPath: cliPath,
                configurationDirectory: configurationDirectory,
                socketPath: socketPath,
                daemonURL: effectiveDaemonURL
            ),
            environment: environment
        )

        setField(
            cliPathField,
            value: cliPath,
            placeholder: Self.isBlank(cliPath) ? cliDiscovery(environment) ?? "" : ""
        )
        setField(
            configurationDirectoryField,
            value: configurationDirectory,
            placeholder: Self.isBlank(configurationDirectory) ? resolved?.configurationDirectory ?? "" : ""
        )
        setField(
            socketPathField,
            value: socketPath,
            placeholder: Self.isBlank(socketPath) ? resolved?.socketPath ?? "" : ""
        )

        let daemonPlaceholder: String
        if !Self.isBlank(storedDaemonURL) {
            daemonPlaceholder = ""
        } else if hasDaemonURLPreference {
            daemonPlaceholder = "UDS (default)"
        } else if !Self.isBlank(environmentDaemonURL) {
            daemonPlaceholder = environmentDaemonURL ?? ""
        } else {
            daemonPlaceholder = "UDS (default)"
        }
        setField(daemonURLField, value: storedDaemonURL, placeholder: daemonPlaceholder)

        let storedTerminal = defaults.string(forKey: AppSettings.terminalProgramKey)
        setField(
            terminalProgramField,
            value: storedTerminal,
            placeholder: Self.isBlank(storedTerminal) ? "Auto-detect (Terminal / iTerm2)" : ""
        )
    }

    /// A blank terminal field removes the override and restores
    /// auto-detection, unlike the connection fields where an explicit empty
    /// value carries meaning.
    private func storeTerminalProgram(_ value: String?) {
        if let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            defaults.set(trimmed, forKey: AppSettings.terminalProgramKey)
        } else {
            defaults.removeObject(forKey: AppSettings.terminalProgramKey)
        }
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard !isPopulatingFields,
              notification.object as? NSTextField === daemonURLField else { return }
        daemonURLEdited = true
    }

    private func setField(_ field: NSTextField?, value: String?, placeholder: String) {
        field?.stringValue = value ?? ""
        field?.placeholderString = Self.isBlank(value) ? placeholder : ""
    }

    private func store(_ value: String?, forKey key: String, explicitEmpty: Bool = false) {
        if !Self.isBlank(value) {
            defaults.set(value ?? "", forKey: key)
        } else if explicitEmpty || defaults.object(forKey: key) != nil {
            // An explicitly cleared existing preference remains an explicit
            // empty value (notably, an empty daemon URL selects UDS).
            defaults.set("", forKey: key)
        } else {
            // Do not turn an untouched placeholder into a persisted override.
            defaults.removeObject(forKey: key)
        }
    }

    private func revealValidationField(for error: Error) {
        if let connectionError = error as? DaemonConnectionError {
            switch connectionError {
            case .invalidSocketPath:
                revealValidationField(socketPathField, destination: .daemonConnection)
            case .invalidDaemonURL:
                revealValidationField(daemonURLField, destination: .daemonConnection)
            }
        } else if let clientError = error as? DaemonClientError {
            switch clientError {
            case .invalidURL, .remoteHTTPURL:
                revealValidationField(daemonURLField, destination: .daemonConnection)
            default:
                break
            }
        } else if error is DiscoveryError {
            revealValidationField(configurationDirectoryField, destination: .spinloop)
        }
    }

    private func revealValidationField(
        _ field: NSTextField?,
        destination: SettingsDestination
    ) {
        selectDestination(destination, announceChange: true)
        window?.makeFirstResponder(field)
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func isBlank(_ value: String?) -> Bool {
        normalized(value) == nil
    }

    private static func sanitisedError(_ error: Error) -> String {
        if error is DaemonConnectionError || error is DaemonClientError || error is DiscoveryError {
            return error.localizedDescription
        }
        return "Invalid settings. Check the paths and daemon URL."
    }
}
