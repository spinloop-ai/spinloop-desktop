import AppKit
import SpinloopDesktopCore

/// Owns the single reusable log window. The window is populated only from the
/// daemon client; it never reads the daemon's local log path or writes output
/// to disk.
@MainActor
public final class LogWindowController: NSObject, NSWindowDelegate {
    public private(set) var window: NSWindow?
    public private(set) var currentInstanceID: String?
    public private(set) var logText = ""
    public private(set) var missingLog = false
    public private(set) var errorMessage: String?
    public private(set) var isFollowing = false
    public private(set) var refreshButton: NSButton?
    public private(set) var followButton: NSButton?

    private var client: any DaemonClient
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private let followingIntervalNanoseconds: UInt64
    private let scrollObserver: (() -> Void)?
    private var textView: NSTextView?
    private var loadTask: Task<Void, Never>?
    private var followTask: Task<Void, Never>?
    private var nextOffset: Int64?
    private var hasAppendBaseline = false
    private var generation = 0

    public init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        followingIntervalNanoseconds: UInt64 = 1_000_000_000,
        scrollToEnd: (() -> Void)? = nil
    ) {
        self.client = client
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.followingIntervalNanoseconds = followingIntervalNanoseconds
        self.scrollObserver = scrollToEnd
        super.init()
    }

    deinit {
        loadTask?.cancel()
        followTask?.cancel()
    }

    public func updateClient(_ newClient: any DaemonClient) {
        client = newClient
    }

    /// Selects an instance and opens its current bounded log tail. The returned
    /// task is for callers and tests that need to await the first load; the menu
    /// intentionally discards it just like its other asynchronous actions.
    @discardableResult
    public func show(instanceId: String) -> Task<Void, Never> {
        stopFollowing()
        let id = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        currentInstanceID = id.isEmpty ? nil : id
        missingLog = false
        errorMessage = nil
        logText = id.isEmpty ? "No engine instance selected." : "Loading logs…"
        ensureWindow()
        return startLoading()
    }

    /// Re-reads the current instance's bounded tail while following is disabled.
    @discardableResult
    public func refresh() -> Task<Void, Never> {
        guard currentInstanceID != nil, !isFollowing else { return Task {} }
        missingLog = false
        errorMessage = nil
        logText = "Loading logs…"
        ensureWindow()
        return startLoading()
    }

    public func toggleFollowing() {
        guard currentInstanceID != nil else { return }
        if isFollowing {
            stopFollowing()
        } else {
            isFollowing = true
            updateControls()
            scrollToEnd()
            startFollowing()
        }
    }

    private func stopFollowing() {
        isFollowing = false
        followTask?.cancel()
        followTask = nil
        generation += 1
        updateControls()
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
            window.delegate = self

            let scroll = NSScrollView(frame: NSRect(x: 20, y: 60, width: 680, height: 380))
            scroll.hasVerticalScroller = true
            scroll.autoresizingMask = [.width, .height]
            let text = NSTextView(frame: scroll.contentView.bounds)
            text.isEditable = false
            text.isSelectable = true
            text.isHorizontallyResizable = false
            text.isVerticallyResizable = true
            text.autoresizingMask = [.width]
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

            let follow = NSButton(
                checkboxWithTitle: "Follow Logs",
                target: self,
                action: #selector(followItem(_:))
            )
            follow.frame = NSRect(x: 130, y: 20, width: 140, height: 32)
            follow.bezelStyle = .regularSquare
            follow.autoresizingMask = [.minYMargin]
            window.contentView?.addSubview(follow)

            self.window = window
            self.textView = text
            self.refreshButton = refresh
            self.followButton = follow
        }
        window?.title = currentInstanceID.map { "Logs — \($0)" } ?? "Engine logs"
        updateControls()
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
        nextOffset = nil
        hasAppendBaseline = false
        guard let id = currentInstanceID else { return Task {} }
        let task = Task { @MainActor in
            do {
                let response = try await self.client.logs(instanceId: id)
                guard current == self.generation, !Task.isCancelled else { return }
                self.applyFullResponse(response)
            } catch is CancellationError {
                return
            } catch {
                guard current == self.generation, !Task.isCancelled else { return }
                self.applyError(error)
            }
        }
        loadTask = task
        return task
    }

    private func startFollowing() {
        followTask?.cancel()
        loadTask?.cancel()
        generation += 1
        let current = generation
        guard let id = currentInstanceID else { return }
        followTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.followingIntervalNanoseconds else { break }
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled, let self else { break }
                guard current == self.generation, self.isFollowing else { break }
                do {
                    if let offset = self.nextOffset {
                        let response = try await self.client.logs(instanceId: id, offset: offset)
                        guard current == self.generation, !Task.isCancelled else { break }
                        self.applyIncrementalResponse(response)
                        if self.missingLog {
                            self.stopFollowing()
                            break
                        }
                    } else {
                        let response = try await self.client.logs(instanceId: id)
                        guard current == self.generation, !Task.isCancelled else { break }
                        self.applyFullResponse(response, shouldScroll: true)
                        if self.missingLog {
                            self.stopFollowing()
                            break
                        }
                    }
                } catch is CancellationError {
                    guard current == self.generation, !Task.isCancelled else { break }
                    self.stopFollowing()
                    break
                } catch {
                    guard current == self.generation, !Task.isCancelled else { break }
                    self.applyError(error)
                    self.stopFollowing()
                    break
                }
            }
        }
    }

    private func applyFullResponse(_ response: LogsResponse, shouldScroll: Bool = false) {
        missingLog = response.missing == true
        errorMessage = nil
        if missingLog {
            logText = "No log exists for this instance."
            nextOffset = nil
            hasAppendBaseline = false
        } else {
            logText = response.content
            nextOffset = response.nextOffset
            hasAppendBaseline = true
        }
        updateText(shouldScroll: shouldScroll && !missingLog && !response.content.isEmpty)
    }

    private func applyIncrementalResponse(_ response: LogsResponse) {
        missingLog = response.missing == true
        errorMessage = nil
        if missingLog {
            logText = "No log exists for this instance."
            nextOffset = nil
            hasAppendBaseline = false
            updateText()
            return
        }

        let replacesContent = response.staleOffset == true || !hasAppendBaseline
        nextOffset = response.nextOffset
        hasAppendBaseline = true
        if replacesContent {
            logText = response.content
            updateText(shouldScroll: true)
        } else if !response.content.isEmpty {
            appendText(response.content)
        }
    }

    private func appendText(_ content: String) {
        logText += content
        guard let textView else { return }
        let attributedContent = NSAttributedString(
            string: content,
            attributes: textView.typingAttributes
        )
        textView.textStorage?.append(attributedContent)
        scrollToEnd()
    }

    private func applyError(_ error: Error) {
        missingLog = false
        nextOffset = nil
        hasAppendBaseline = false
        let message = Self.sanitisedError(error)
        errorMessage = message
        logText = message
        updateText()
    }

    public func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let textView,
              let scrollView = textView.enclosingScrollView else { return }
        window.contentView?.layoutSubtreeIfNeeded()

        let width = scrollView.contentSize.width
        var frame = textView.frame
        frame.size.width = width
        textView.frame = frame
        if let textContainer = textView.textContainer {
            var size = textContainer.size
            size.width = max(0, width - textView.textContainerInset.width * 2)
            textContainer.size = size
        }
        if isFollowing {
            scrollToEnd()
        }
    }

    public func windowWillClose(_ notification: Notification) {
        stopFollowing()
    }

    private func updateControls() {
        refreshButton?.isEnabled = !isFollowing
        followButton?.isEnabled = currentInstanceID != nil
        followButton?.state = isFollowing ? .on : .off
    }

    private func updateText(shouldScroll: Bool = false) {
        guard let textView else { return }
        if textView.string != logText {
            textView.string = logText
        }
        guard shouldScroll else { return }
        scrollToEnd()
    }

    private func scrollToEnd() {
        guard let textView else { return }
        if let textContainer = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: textContainer)
        }
        let end = NSRange(location: textView.string.utf16.count, length: 0)
        textView.scrollRangeToVisible(end)
        scrollObserver?()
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

    @objc private func followItem(_ sender: NSButton) {
        toggleFollowing()
    }
}
