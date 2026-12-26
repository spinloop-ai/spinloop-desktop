import AppKit
import SpinloopDesktopCore

@MainActor
public final class SettingsWindowController: NSObject {
    public private(set) var window: NSWindow?
    public private(set) var cliPathField: NSTextField?
    public private(set) var configurationDirectoryField: NSTextField?
    public private(set) var socketPathField: NSTextField?
    public private(set) var daemonURLField: NSTextField?
    public private(set) var errorMessage: String?

    private let defaults: UserDefaults
    private let environment: [String: String]
    private let apply: (DaemonConnectionSettings) throws -> Void
    private let openWindow: ((NSWindow) -> Void)?
    private var errorField: NSTextField?

    public init(
        defaults: UserDefaults,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        apply: @escaping (DaemonConnectionSettings) throws -> Void,
        openWindow: ((NSWindow) -> Void)? = nil
    ) {
        self.defaults = defaults
        self.environment = environment
        self.apply = apply
        self.openWindow = openWindow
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
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// Validates and saves only the four non-credential settings. A false
    /// result leaves the window open with a sanitised inline error.
    @discardableResult
    public func save() -> Bool {
        let settings = DaemonConnectionSettings(
            cliPath: cliPathField?.stringValue,
            configurationDirectory: configurationDirectoryField?.stringValue,
            socketPath: socketPathField?.stringValue,
            daemonURL: daemonURLField?.stringValue
        )
        do {
            _ = try DaemonConnectionResolver.resolve(settings: settings, environment: environment)
            defaults.set(settings.cliPath ?? "", forKey: AppSettings.cliPathKey)
            defaults.set(settings.configurationDirectory ?? "", forKey: AppSettings.configDirectoryKey)
            defaults.set(settings.socketPath ?? "", forKey: AppSettings.socketPathKey)
            defaults.set(settings.daemonURL ?? "", forKey: AppSettings.daemonURLKey)
            try apply(settings)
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
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 360),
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
            "Daemon URL (optional)"
        ]
        var textFields: [NSTextField] = []
        for (index, title) in fields.enumerated() {
            let y = CGFloat(270 - index * 60)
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

        let error = NSTextField(labelWithString: "")
        error.frame = NSRect(x: 24, y: 62, width: 566, height: 36)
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
        cliPathField?.stringValue = defaults.string(forKey: AppSettings.cliPathKey) ?? ""
        configurationDirectoryField?.stringValue = defaults.string(forKey: AppSettings.configDirectoryKey) ?? ""
        socketPathField?.stringValue = defaults.string(forKey: AppSettings.socketPathKey) ?? ""
        if defaults.object(forKey: AppSettings.daemonURLKey) != nil {
            daemonURLField?.stringValue = defaults.string(forKey: AppSettings.daemonURLKey) ?? ""
        } else {
            daemonURLField?.stringValue = environment["SPINLOOP_DAEMON_URL"] ?? ""
        }
    }

    private static func sanitisedError(_ error: Error) -> String {
        if error is DaemonConnectionError || error is DaemonClientError {
            return error.localizedDescription
        }
        return "Invalid settings. Check the paths and daemon URL."
    }
}
