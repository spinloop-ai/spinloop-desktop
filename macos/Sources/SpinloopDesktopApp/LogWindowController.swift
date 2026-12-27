import AppKit
import SpinloopDesktopCore

/// Owns the single reusable log window. The window is populated only from the
/// daemon client; it never reads the daemon's local log path or writes output
/// to disk.
@MainActor
public final class LogWindowController: NSObject {
    public private(set) var window: NSWindow?
    public private(set) var currentInstanceID: String?
    public private(set) var logText = ""
    public private(set) var missingLog = false
    public private(set) var errorMessage: String?

    private var client: any DaemonClient
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private var textView: NSTextView?
    private var loadTask: Task<Void, Never>?
    private var generation = 0

    public init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil
    ) {
        self.client = client
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        super.init()
    }

    deinit {
        loadTask?.cancel()
    }

    public func updateClient(_ newClient: any DaemonClient) {
        client = newClient
    }

    /// Selects an instance and opens its current bounded log tail. The returned
    /// task is for callers and tests that need to await the first load; the menu
    /// intentionally discards it just like its other asynchronous actions.
    @discardableResult
    public func show(instanceId: String) -> Task<Void, Never> {
        let id = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        currentInstanceID = id.isEmpty ? nil : id
        missingLog = false
        errorMessage = nil
        logText = id.isEmpty ? "No engine instance selected." : "Loading logs…"
        ensureWindow()
        return startLoading()
    }

    /// Re-reads the current instance's bounded tail. There is deliberately no
    /// timer or polling task behind this method.
    @discardableResult
    public func refresh() -> Task<Void, Never> {
        guard currentInstanceID != nil else { return Task {} }
        missingLog = false
        errorMessage = nil
        logText = "Loading logs…"
        ensureWindow()
        return startLoading()
    }

    private func ensureWindow() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false

            let scroll = NSScrollView(frame: NSRect(x: 20, y: 60, width: 680, height: 380))
            scroll.hasVerticalScroller = true
            scroll.autoresizingMask = [.width, .height]
            let text = NSTextView(frame: scroll.contentView.bounds)
            text.isEditable = false
            text.isSelectable = true
            text.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            text.textContainer?.widthTracksTextView = true
            scroll.documentView = text
            window.contentView?.addSubview(scroll)

            let refresh = NSButton(frame: NSRect(x: 20, y: 20, width: 100, height: 32))
            refresh.title = "Refresh"
            refresh.bezelStyle = .rounded
            refresh.target = self
            refresh.action = #selector(refreshItem(_:))
            refresh.autoresizingMask = [.minYMargin]
            window.contentView?.addSubview(refresh)

            self.window = window
            self.textView = text
        }
        window?.title = currentInstanceID.map { "Logs — \($0)" } ?? "Engine logs"
        updateText()
        if let window {
            if let openWindow {
                openWindow(window)
            } else {
                windowPresentation.present(window)
            }
        }
    }

    private func startLoading() -> Task<Void, Never> {
        generation += 1
        let current = generation
        loadTask?.cancel()
        guard let id = currentInstanceID else { return Task {} }
        let task = Task { @MainActor in
            do {
                let response = try await self.client.logs(instanceId: id)
                guard current == self.generation, !Task.isCancelled else { return }
                self.missingLog = response.missing == true
                self.errorMessage = nil
                self.logText = self.missingLog ? "No log exists for this instance." : response.content
                self.updateText()
            } catch is CancellationError {
                return
            } catch {
                guard current == self.generation, !Task.isCancelled else { return }
                self.missingLog = false
                self.errorMessage = Self.sanitisedError(error)
                self.logText = self.errorMessage ?? DaemonClientError.transportFailure.localizedDescription
                self.updateText()
            }
        }
        loadTask = task
        return task
    }

    private func updateText() {
        textView?.string = logText
    }

    private static func sanitisedError(_ error: Error) -> String {
        if let error = error as? DaemonClientError {
            return error.localizedDescription
        }
        // Arbitrary transport and decoder errors can contain paths, URLs, or
        // response details. Only the client's explicit safe errors are shown.
        return DaemonClientError.transportFailure.localizedDescription
    }

    @objc private func refreshItem(_ sender: NSButton) {
        _ = refresh()
    }
}
