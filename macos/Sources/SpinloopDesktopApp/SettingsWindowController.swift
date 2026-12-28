import AppKit
import SpinloopDesktopCore

@MainActor
public final class SettingsWindowController: NSObject {
    public private(set) var window: NSWindow?
    public private(set) var cliPathField: NSTextField?
    public private(set) var configurationDirectoryField: NSTextField?
    public private(set) var socketPathField: NSTextField?
    public private(set) var daemonURLField: NSTextField?
    public private(set) var terminalProgramField: NSTextField?
    public private(set) var errorMessage: String?

    private let defaults: UserDefaults
    private let environment: [String: String]
    private let apply: (DaemonConnectionSettings) throws -> Void
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private let cliDiscovery: ([String: String]) -> String?
    private var errorField: NSTextField?

    public init(
        defaults: UserDefaults,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        apply: @escaping (DaemonConnectionSettings) throws -> Void,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        cliDiscovery: (([String: String]) -> String?)? = nil
    ) {
        self.defaults = defaults
        self.environment = environment
        self.apply = apply
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.cliDiscovery = cliDiscovery ?? { CLIDiscovery.discover(environment: $0) }
        super.init()
    }

    public func show() {
        if window == nil {
            createWindow()
        }
        populateFields()
        errorMessage = nil
        errorField?.stringValue = ""
        if let window {
            if let openWindow {
                openWindow(window)
            } else {
                windowPresentation.present(window)
            }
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
            cliPath: cliPathField?.stringValue,
            configurationDirectory: configurationDirectoryField?.stringValue,
            socketPath: socketPathField?.stringValue,
            daemonURL: daemonURLField?.stringValue
        )
        let hasDaemonURLPreference = defaults.object(forKey: AppSettings.daemonURLKey) != nil
        let effectiveDaemonURL = hasDaemonURLPreference || !Self.isBlank(settings.daemonURL)
            ? settings.daemonURL
            : environment["SPINLOOP_DAEMON_URL"]
        let settingsToApply = DaemonConnectionSettings(
            cliPath: Self.isBlank(settings.cliPath) ? nil : settings.cliPath,
            configurationDirectory: Self.isBlank(settings.configurationDirectory) ? nil : settings.configurationDirectory,
            socketPath: Self.isBlank(settings.socketPath) ? nil : settings.socketPath,
            daemonURL: hasDaemonURLPreference && Self.isBlank(settings.daemonURL) ? "" : effectiveDaemonURL
        )
        do {
            _ = try DaemonConnectionResolver.resolve(settings: settingsToApply, environment: environment)
            store(settings.cliPath, forKey: AppSettings.cliPathKey)
            store(settings.configurationDirectory, forKey: AppSettings.configDirectoryKey)
            store(settings.socketPath, forKey: AppSettings.socketPathKey)
            store(settings.daemonURL, forKey: AppSettings.daemonURLKey)
            storeTerminalProgram(terminalProgramField?.stringValue)
            try apply(settingsToApply)
            errorMessage = nil
            errorField?.stringValue = ""
            window?.close()
            return true
        } catch {
            errorMessage = Self.sanitisedError(error)
            errorField?.stringValue = errorMessage ?? "Invalid settings."
            return false
        }
    }

    @objc private func saveItem(_ sender: NSButton) {
        _ = save()
    }

    @objc private func cancelItem(_ sender: NSButton) {
        window?.close()
    }

    private func createWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Spinloop Settings"
        window.isReleasedWhenClosed = false

        let fields = [
            "Spinloop CLI path",
            "Configuration directory",
            "Unix socket path",
            "Daemon URL (optional)",
            "Terminal program"
        ]
        var textFields: [NSTextField] = []
        for (index, title) in fields.enumerated() {
            let y = CGFloat(330 - index * 60)
            let label = NSTextField(labelWithString: title)
            label.frame = NSRect(x: 24, y: y + 5, width: 190, height: 22)
            window.contentView?.addSubview(label)
            let field = NSTextField(frame: NSRect(x: 220, y: y, width: 370, height: 24))
            field.isBezeled = true
            field.drawsBackground = true
            textFields.append(field)
            window.contentView?.addSubview(field)
        }
        self.cliPathField = textFields[0]
        self.configurationDirectoryField = textFields[1]
        self.socketPathField = textFields[2]
        self.daemonURLField = textFields[3]
        self.terminalProgramField = textFields[4]

        let error = NSTextField(labelWithString: "")
        error.frame = NSRect(x: 24, y: 56, width: 566, height: 28)
        error.maximumNumberOfLines = 2
        error.textColor = NSColor.systemRed
        errorField = error
        window.contentView?.addSubview(error)

        let cancel = NSButton(frame: NSRect(x: 390, y: 20, width: 90, height: 32))
        cancel.title = "Cancel"
        cancel.bezelStyle = .rounded
        cancel.target = self
        cancel.action = #selector(cancelItem(_:))
        window.contentView?.addSubview(cancel)
        let save = NSButton(frame: NSRect(x: 490, y: 20, width: 100, height: 32))
        save.title = "Save"
        save.bezelStyle = .rounded
        save.target = self
        save.action = #selector(saveItem(_:))
        window.contentView?.addSubview(save)
        self.window = window
    }

    private func populateFields() {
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

    private func setField(_ field: NSTextField?, value: String?, placeholder: String) {
        field?.stringValue = value ?? ""
        field?.placeholderString = Self.isBlank(value) ? placeholder : ""
    }

    private func store(_ value: String?, forKey key: String) {
        if !Self.isBlank(value) {
            defaults.set(value ?? "", forKey: key)
        } else if defaults.object(forKey: key) != nil {
            // An explicitly cleared existing preference remains an explicit
            // empty value (notably, an empty daemon URL selects UDS).
            defaults.set("", forKey: key)
        } else {
            // Do not turn an untouched placeholder into a persisted override.
            defaults.removeObject(forKey: key)
        }
    }

    private static func isBlank(_ value: String?) -> Bool {
        guard let value else { return true }
        return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func sanitisedError(_ error: Error) -> String {
        if error is DaemonConnectionError || error is DaemonClientError {
            return error.localizedDescription
        }
        return "Invalid settings. Check the paths and daemon URL."
    }
}
