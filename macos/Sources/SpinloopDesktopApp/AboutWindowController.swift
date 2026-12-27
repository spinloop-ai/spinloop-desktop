import AppKit
import SpinloopDesktopCore

/// Owns the reusable About window. Desktop metadata is available immediately;
/// the daemon version is fetched once per opening or client update.
@MainActor
public final class AboutWindowController: NSObject {
    public private(set) var window: NSWindow?
    public private(set) var desktopVersion = "dev"
    public private(set) var daemonVersion = MenuPresentation.unavailable
    public private(set) var errorMessage: String?
    public private(set) var desktopVersionField: NSTextField?
    public private(set) var daemonVersionField: NSTextField?
    public private(set) var websiteButton: NSButton?
    public private(set) var errorField: NSTextField?
    public let websiteURL = URL(string: "https://spinloop.ai")!

    private var client: any DaemonClient
    private let versionProvider: () -> String
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private let openURL: (URL) -> Void
    private var loadTask: Task<Void, Never>?
    private var generation = 0

    public init(
        client: any DaemonClient,
        versionProvider: @escaping () -> String = { AppVersion.current() },
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.client = client
        self.versionProvider = versionProvider
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.openURL = openURL
        super.init()
    }

    deinit {
        loadTask?.cancel()
    }

    public func updateClient(_ newClient: any DaemonClient) {
        client = newClient
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        if window != nil {
            daemonVersion = "Loading…"
            errorMessage = nil
            updateFields()
            _ = startPing()
        }
    }

    /// Opens the window and starts one on-demand ping. The returned task lets
    /// callers and tests await the first result; the menu discards it.
    @discardableResult
    public func show() -> Task<Void, Never> {
        let version = versionProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        desktopVersion = version.isEmpty ? "dev" : version
        daemonVersion = "Loading…"
        errorMessage = nil
        ensureWindow()
        updateFields()
        return startPing()
    }

    public func openWebsite() {
        openURL(websiteURL)
    }

    private func ensureWindow() {
        if window == nil {
            createWindow()
        }
        if let window {
            if let openWindow {
                openWindow(window)
            } else {
                windowPresentation.present(window)
            }
        }
    }

    private func createWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 250),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "About Spinloop Desktop"
        window.isReleasedWhenClosed = false

        let title = NSTextField(labelWithString: "Spinloop Desktop")
        title.font = .boldSystemFont(ofSize: 18)
        title.frame = NSRect(x: 24, y: 190, width: 372, height: 28)
        window.contentView?.addSubview(title)

        let desktopLabel = NSTextField(labelWithString: "Desktop version")
        desktopLabel.frame = NSRect(x: 24, y: 145, width: 130, height: 22)
        window.contentView?.addSubview(desktopLabel)
        let desktopValue = NSTextField(labelWithString: "")
        desktopValue.frame = NSRect(x: 160, y: 145, width: 236, height: 22)
        desktopValue.isSelectable = true
        window.contentView?.addSubview(desktopValue)

        let daemonLabel = NSTextField(labelWithString: "Daemon version")
        daemonLabel.frame = NSRect(x: 24, y: 105, width: 130, height: 22)
        window.contentView?.addSubview(daemonLabel)
        let daemonValue = NSTextField(labelWithString: "")
        daemonValue.frame = NSRect(x: 160, y: 105, width: 236, height: 22)
        daemonValue.isSelectable = true
        window.contentView?.addSubview(daemonValue)

        let websiteLabel = NSTextField(labelWithString: "Website")
        websiteLabel.frame = NSRect(x: 24, y: 65, width: 130, height: 22)
        window.contentView?.addSubview(websiteLabel)
        let website = NSButton(title: "spinloop.ai", target: self, action: #selector(openWebsiteItem(_:)))
        website.bezelStyle = .rounded
        website.isBordered = false
        website.contentTintColor = .linkColor
        website.frame = NSRect(x: 160, y: 61, width: 236, height: 28)
        window.contentView?.addSubview(website)

        let error = NSTextField(labelWithString: "")
        error.frame = NSRect(x: 24, y: 20, width: 372, height: 32)
        error.maximumNumberOfLines = 2
        error.textColor = .systemRed
        window.contentView?.addSubview(error)

        self.window = window
        desktopVersionField = desktopValue
        daemonVersionField = daemonValue
        websiteButton = website
        errorField = error
    }

    private func startPing() -> Task<Void, Never> {
        generation += 1
        let current = generation
        loadTask?.cancel()
        let client = self.client
        let task = Task { @MainActor in
            do {
                let response = try await client.ping()
                guard response.status == "ok",
                      !response.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DaemonClientError.invalidResponse("")
                }
                guard current == self.generation, !Task.isCancelled else { return }
                self.daemonVersion = response.version
                self.errorMessage = nil
                self.updateFields()
            } catch is CancellationError {
                return
            } catch {
                guard current == self.generation, !Task.isCancelled else { return }
                self.daemonVersion = MenuPresentation.unavailable
                self.errorMessage = Self.sanitisedError(error)
                self.updateFields()
            }
        }
        loadTask = task
        return task
    }

    private func updateFields() {
        desktopVersionField?.stringValue = desktopVersion
        daemonVersionField?.stringValue = daemonVersion
        errorField?.stringValue = errorMessage ?? ""
    }

    private static func sanitisedError(_ error: Error) -> String {
        if let error = error as? DaemonClientError {
            return error.localizedDescription
        }
        return DaemonClientError.transportFailure.localizedDescription
    }

    @objc private func openWebsiteItem(_ sender: NSButton) {
        openWebsite()
    }
}
