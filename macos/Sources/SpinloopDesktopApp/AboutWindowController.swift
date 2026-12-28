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
    public private(set) var iconView: NSImageView?
    public private(set) var errorField: NSTextField?
    public let websiteURL = URL(string: "https://spinloop.ai")!

    private var client: (any DaemonClient)?
    private let versionProvider: () -> String
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private let openURL: (URL) -> Void
    private let announce: (String) -> Void
    private var loadTask: Task<Void, Never>?
    private var generation = 0

    public convenience init(
        client: any DaemonClient,
        versionProvider: @escaping () -> String = { AppVersion.current() },
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.init(
            client: client,
            versionProvider: versionProvider,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            openURL: openURL,
            announce: nil
        )
    }

    public convenience init(
        client: (any DaemonClient)?,
        versionProvider: @escaping () -> String = { AppVersion.current() },
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.init(
            client: client,
            versionProvider: versionProvider,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            openURL: openURL,
            announce: nil
        )
    }

    public init(
        client: (any DaemonClient)?,
        versionProvider: @escaping () -> String = { AppVersion.current() },
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        announce: ((String) -> Void)?
    ) {
        self.client = client
        self.versionProvider = versionProvider
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.openURL = openURL
        self.announce = announce ?? WindowLayout.announce
        super.init()
    }

    deinit {
        loadTask?.cancel()
    }

    public func updateClient(_ newClient: any DaemonClient) {
        updateClient(Optional(newClient))
    }

    public func updateClient(_ newClient: (any DaemonClient)?) {
        client = newClient
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        if window != nil {
            daemonVersion = newClient == nil ? MenuPresentation.unavailable : "Loading…"
            errorMessage = nil
            updateFields()
            if newClient != nil {
                _ = startPing()
            } else {
                announce("Daemon version unavailable.")
            }
        }
    }

    /// Opens the window and starts one on-demand ping. The returned task lets
    /// callers and tests await the first result; the menu discards it.
    @discardableResult
    public func show() -> Task<Void, Never> {
        let isVisible = window?.isVisible == true
        let version = versionProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        desktopVersion = version.isEmpty ? "dev" : version
        daemonVersion = client == nil ? MenuPresentation.unavailable : "Loading…"
        errorMessage = nil
        ensureWindow()
        updateFields()
        if !isVisible {
            window?.makeFirstResponder(websiteButton)
        }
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
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "About Spinloop Desktop"
        window.isReleasedWhenClosed = false
        let contentView = window.contentView!

        let iconView = NSImageView(frame: .zero)
        iconView.image = SpinloopAppIcon.makeAboutImage(side: 64)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setAccessibilityRole(.image)
        iconView.setAccessibilityLabel("Spinloop Desktop app icon")
        iconView.setAccessibilityHelp("Spinloop Desktop application icon")
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 64).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 64).isActive = true
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentHuggingPriority(.required, for: .vertical)

        let title = WindowLayout.label(
            "Spinloop Desktop",
            font: .boldSystemFont(ofSize: 20)
        )
        title.setContentHuggingPriority(.required, for: .vertical)
        let header = WindowLayout.horizontalStack(spacing: 16)
        header.addArrangedSubview(iconView)
        header.addArrangedSubview(title)
        header.setContentHuggingPriority(.required, for: .vertical)

        let desktopValue = NSTextField(labelWithString: "")
        desktopValue.isSelectable = true
        desktopValue.font = .systemFont(ofSize: 13)
        let daemonValue = NSTextField(labelWithString: "")
        daemonValue.isSelectable = true
        daemonValue.font = .systemFont(ofSize: 13)

        let desktopRow = WindowLayout.row(
            labelText: "Desktop version",
            control: desktopValue,
            labelWidth: 130
        )
        let daemonRow = WindowLayout.row(
            labelText: "Daemon version",
            control: daemonValue,
            labelWidth: 130
        )

        let website = NSButton(frame: .zero)
        website.title = "spinloop.ai"
        website.bezelStyle = .regularSquare
        website.isBordered = false
        website.contentTintColor = .linkColor
        website.font = .systemFont(ofSize: 13)
        website.alignment = .left
        website.attributedTitle = NSAttributedString(
            string: "spinloop.ai",
            attributes: [
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        )
        website.target = self
        website.action = #selector(openWebsiteItem(_:))
        website.refusesFirstResponder = false
        website.setAccessibilityRole(.link)
        website.setAccessibilitySubrole(.textLink)
        website.setAccessibilityLabel("Spinloop website")
        website.setAccessibilityHelp("Opens https://spinloop.ai")
        website.setAccessibilityURL(websiteURL)
        website.translatesAutoresizingMaskIntoConstraints = false
        let websiteRow = WindowLayout.row(
            labelText: "Website",
            control: website,
            labelWidth: 130
        )

        let error = WindowLayout.label("")
        error.maximumNumberOfLines = 2
        error.textColor = .systemRed
        error.setContentHuggingPriority(.required, for: .vertical)

        let content = WindowLayout.verticalStack()
        WindowLayout.addArrangedSubview(header, to: content)
        WindowLayout.addArrangedSubview(desktopRow, to: content)
        WindowLayout.addArrangedSubview(daemonRow, to: content)
        WindowLayout.addArrangedSubview(websiteRow, to: content)
        content.setCustomSpacing(16, after: websiteRow)
        WindowLayout.addArrangedSubview(error, to: content)
        contentView.addSubview(content)
        header.setAccessibilityChildrenInNavigationOrder([iconView, title])
        content.setAccessibilityChildrenInNavigationOrder([header, desktopRow, daemonRow, websiteRow, error])
        contentView.setAccessibilityChildrenInNavigationOrder([content])
        WindowLayout.pinTopLeadingTrailing(content, to: contentView)
        content.bottomAnchor.constraint(
            lessThanOrEqualTo: contentView.bottomAnchor,
            constant: -WindowLayout.margin
        ).isActive = true

        self.window = window
        desktopVersionField = desktopValue
        daemonVersionField = daemonValue
        websiteButton = website
        self.iconView = iconView
        errorField = error
    }

    private func startPing() -> Task<Void, Never> {
        generation += 1
        let current = generation
        loadTask?.cancel()
        guard let client = self.client else {
            loadTask = nil
            daemonVersion = MenuPresentation.unavailable
            updateFields()
            announce("Daemon version unavailable.")
            return Task {}
        }
        announce("Loading daemon version.")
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
                self.announce("Daemon version updated.")
            } catch is CancellationError {
                return
            } catch {
                guard current == self.generation, !Task.isCancelled else { return }
                self.daemonVersion = MenuPresentation.unavailable
                self.errorMessage = Self.sanitisedError(error)
                self.updateFields()
                self.announce(self.errorMessage ?? DaemonClientError.transportFailure.localizedDescription)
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
