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
    public private(set) var textView: NSTextView?
    public private(set) var scrollView: NSScrollView?
    public private(set) var refreshButton: NSButton?
    public private(set) var followButton: NSButton?

    private var client: any DaemonClient
    private let openWindow: ((NSWindow) -> Void)?
    private let windowPresentation: WindowPresentation
    private let followingIntervalNanoseconds: UInt64
    private let scrollObserver: (() -> Void)?
    private let announce: (String) -> Void
    private var loadTask: Task<Void, Never>?
    private var followTask: Task<Void, Never>?
    private var nextOffset: Int64?
    private var hasAppendBaseline = false
    private var generation = 0

    private init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)?,
        windowPresentation: WindowPresentation?,
        followingIntervalNanoseconds: UInt64,
        scrollToEnd: (() -> Void)?,
        announcement: ((String) -> Void)?
    ) {
        self.client = client
        self.openWindow = openWindow
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.followingIntervalNanoseconds = followingIntervalNanoseconds
        self.scrollObserver = scrollToEnd
        self.announce = announcement ?? WindowLayout.announce
        super.init()
    }

    public convenience init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil
    ) {
        self.init(
            client: client,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            followingIntervalNanoseconds: 1_000_000_000,
            scrollToEnd: nil,
            announcement: nil
        )
    }

    public convenience init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        followingIntervalNanoseconds: UInt64,
        scrollToEnd: (() -> Void)?
    ) {
        self.init(
            client: client,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            followingIntervalNanoseconds: followingIntervalNanoseconds,
            scrollToEnd: scrollToEnd,
            announcement: nil
        )
    }

    public convenience init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        followingIntervalNanoseconds: UInt64,
        scrollToEnd: (() -> Void)?,
        announce: ((String) -> Void)?
    ) {
        self.init(
            client: client,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            followingIntervalNanoseconds: followingIntervalNanoseconds,
            scrollToEnd: scrollToEnd,
            announcement: announce
        )
    }

    public convenience init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        followingIntervalNanoseconds: UInt64
    ) {
        self.init(
            client: client,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            followingIntervalNanoseconds: followingIntervalNanoseconds,
            scrollToEnd: nil,
            announcement: nil
        )
    }

    public convenience init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        scrollToEnd: (() -> Void)?
    ) {
        self.init(
            client: client,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            followingIntervalNanoseconds: 1_000_000_000,
            scrollToEnd: scrollToEnd,
            announcement: nil
        )
    }

    public convenience init(
        client: any DaemonClient,
        openWindow: ((NSWindow) -> Void)? = nil,
        windowPresentation: WindowPresentation? = nil,
        announce: ((String) -> Void)?
    ) {
        self.init(
            client: client,
            openWindow: openWindow,
            windowPresentation: windowPresentation,
            followingIntervalNanoseconds: 1_000_000_000,
            scrollToEnd: nil,
            announcement: announce
        )
    }

    deinit {
        loadTask?.cancel()
        followTask?.cancel()
    }

    public func updateClient(_ newClient: any DaemonClient) {
        client = newClient
        stopFollowing()
        loadTask?.cancel()
        loadTask = nil
        nextOffset = nil
        hasAppendBaseline = false
        if window != nil {
            missingLog = false
            errorMessage = nil
            logText = "Connection changed. Refresh to reload logs."
            updateText()
            announce(logText)
        }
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
        let isVisible = window?.isVisible == true
        if window == nil {
            createWindow()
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
            if !isVisible {
                window.makeFirstResponder(textView)
            }
        }
    }

    private func createWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Engine logs"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 480, height: 320)
        window.delegate = self
        let contentView = window.contentView!

        let scroll = NSScrollView(frame: .zero)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        let text = NSTextView(frame: scroll.contentView.bounds)
        text.isEditable = false
        text.isSelectable = true
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.isHorizontallyResizable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityRole(.textArea)
        text.setAccessibilityLabel("Engine logs")
        text.setAccessibilityHelp("Bounded log output for the selected engine instance")
        scroll.documentView = text

        let refresh = NSButton(frame: .zero)
        refresh.title = "Refresh"
        refresh.bezelStyle = .rounded
        refresh.target = self
        refresh.action = #selector(refreshItem(_:))
        refresh.keyEquivalent = "r"
        refresh.keyEquivalentModifierMask = .command
        refresh.refusesFirstResponder = false
        refresh.setAccessibilityLabel("Refresh logs")
        refresh.setAccessibilityHelp("Fetch the latest bounded log tail (Command–R)")
        refresh.translatesAutoresizingMaskIntoConstraints = false

        let follow = NSButton(
            checkboxWithTitle: "Follow Logs",
            target: self,
            action: #selector(followItem(_:))
        )
        follow.bezelStyle = .regularSquare
        follow.refusesFirstResponder = false
        follow.setAccessibilityLabel("Follow logs")
        follow.setAccessibilityHelp("Continuously append new log output")
        follow.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(scroll)
        contentView.addSubview(refresh)
        contentView.addSubview(follow)
        contentView.setAccessibilityChildrenInNavigationOrder([scroll, follow, refresh])
        refresh.setContentHuggingPriority(.required, for: .horizontal)
        follow.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            scroll.bottomAnchor.constraint(equalTo: refresh.topAnchor, constant: -12),
            follow.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            follow.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
            follow.trailingAnchor.constraint(lessThanOrEqualTo: refresh.leadingAnchor, constant: -12),
            refresh.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            refresh.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
            refresh.centerYAnchor.constraint(equalTo: follow.centerYAnchor)
        ])

        self.window = window
        self.textView = text
        self.scrollView = scroll
        self.refreshButton = refresh
        self.followButton = follow
        contentView.layoutSubtreeIfNeeded()
        scroll.layoutSubtreeIfNeeded()
        text.layoutSubtreeIfNeeded()
    }

    private func startLoading() -> Task<Void, Never> {
        generation += 1
        let current = generation
        loadTask?.cancel()
        nextOffset = nil
        hasAppendBaseline = false
        guard let id = currentInstanceID else {
            announce(logText)
            return Task {}
        }
        let client = self.client
        announce("Loading logs.")
        let task = Task { @MainActor in
            do {
                let response = try await client.logs(instanceId: id)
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
        let client = self.client
        followTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.followingIntervalNanoseconds else { break }
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled, let self else { break }
                guard current == self.generation, self.isFollowing else { break }
                do {
                    if let offset = self.nextOffset {
                        let response = try await client.logs(instanceId: id, offset: offset)
                        guard current == self.generation, !Task.isCancelled else { break }
                        self.applyIncrementalResponse(response)
                        if self.missingLog {
                            self.stopFollowing()
                            break
                        }
                    } else {
                        let response = try await client.logs(instanceId: id)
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
        announce(missingLog ? "No log exists for this instance." : "Logs loaded.")
    }

    private func applyIncrementalResponse(_ response: LogsResponse) {
        missingLog = response.missing == true
        errorMessage = nil
        if missingLog {
            logText = "No log exists for this instance."
            nextOffset = nil
            hasAppendBaseline = false
            updateText()
            announce("No log exists for this instance.")
            return
        }

        let replacesContent = response.staleOffset == true || !hasAppendBaseline
        nextOffset = response.nextOffset
        hasAppendBaseline = true
        if replacesContent {
            logText = response.content
            updateText(shouldScroll: true)
            announce("Logs updated.")
        } else if !response.content.isEmpty {
            appendText(response.content)
            announce("Logs updated.")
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
        announce(message)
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
