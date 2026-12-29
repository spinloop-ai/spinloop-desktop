import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private struct LogFailure: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@Suite(.serialized)
@MainActor
struct LogWindowControllerTests {
    private func makeController(
        _ client: FakeDaemonClient,
        followingIntervalNanoseconds: UInt64 = 1_000_000_000,
        scrollToEnd: (() -> Void)? = nil
    ) -> LogWindowController {
        LogWindowController(
            client: client,
            openWindow: { _ in },
            followingIntervalNanoseconds: followingIntervalNanoseconds,
            scrollToEnd: scrollToEnd,
            announce: { _ in }
        )
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func scrollView(for controller: LogWindowController) throws -> NSScrollView {
        let contentView = try #require(controller.window?.contentView)
        return try #require(contentView.subviews.compactMap { $0 as? NSScrollView }.first)
    }

    private func textView(for controller: LogWindowController) throws -> NSTextView {
        let scrollView = try scrollView(for: controller)
        return try #require(scrollView.documentView as? NSTextView)
    }

    @Test func testShowDisplaysLogForNonRunningInstance() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "crash-output", nextOffset: 12, size: 12)
        let controller = makeController(client)

        await controller.show(instanceId: "engine-1").value

        #expect(controller.currentInstanceID == "engine-1")
        #expect(controller.window?.title == "Logs — engine-1")
        #expect(controller.logText == "crash-output")
        #expect(client.logRequests == ["engine-1"])
    }

    @Test func testRefreshReadsNewTailWithoutBackgroundPolling() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client)
        await controller.show(instanceId: "engine-1").value

        client.logResponse = LogsResponse(content: "second", nextOffset: 6, size: 6)
        await controller.refresh().value

        #expect(controller.logText == "second")
        #expect(client.logRequests == ["engine-1", "engine-1"])
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(client.logRequests.count == 2, "refresh must not start a polling task")
    }

    @Test func testCancelledLoadDoesNotShowFailure() async {
        let client = FakeDaemonClient()
        client.logHandler = { _ in throw CancellationError() }
        let controller = makeController(client)

        await controller.show(instanceId: "engine-1").value

        #expect(controller.errorMessage == nil)
        #expect(controller.logText == "Loading logs…")
    }

    @Test func testBlankInstanceDisablesLogControls() async {
        let client = FakeDaemonClient()
        let controller = makeController(client)

        await controller.show(instanceId: " ").value
        await controller.refresh().value
        controller.toggleFollowing()

        #expect(controller.currentInstanceID == nil)
        #expect(controller.logText == "No engine instance selected.")
        #expect(controller.window?.title == "Engine logs")
        #expect(controller.followButton?.isEnabled == false)
        #expect(!controller.isFollowing)
        #expect(client.logRequests.isEmpty)
    }

    @Test func testWindowButtonsInvokeRefreshAndFollowActions() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client)
        await controller.show(instanceId: "engine-1").value
        client.logResponse = LogsResponse(content: "second", nextOffset: 6, size: 6)

        controller.refreshButton?.performClick(nil)
        await waitUntil { controller.logText == "second" }

        #expect(controller.logText == "second")
        #expect(client.logRequests == ["engine-1", "engine-1"])

        controller.followButton?.performClick(nil)
        #expect(controller.isFollowing)
        #expect(controller.refreshButton?.isEnabled == false)

        controller.followButton?.performClick(nil)
        #expect(!controller.isFollowing)
        #expect(controller.refreshButton?.isEnabled == true)
    }

    @Test func testFollowToggleDisablesAndGuardsRefresh() async {
        let client = FakeDaemonClient()
        let controller = makeController(client)
        await controller.show(instanceId: "engine-1").value

        #expect(controller.followButton?.title == "Follow Logs")
        #expect(controller.followButton?.bezelStyle == .regularSquare)
        #expect(controller.followButton?.state == .off)
        #expect(controller.refreshButton?.isEnabled == true)

        controller.toggleFollowing()

        #expect(controller.isFollowing)
        #expect(controller.followButton?.state == .on)
        #expect(controller.refreshButton?.isEnabled == false)
        await controller.refresh().value
        #expect(client.logRequests == ["engine-1"])

        controller.toggleFollowing()

        #expect(!controller.isFollowing)
        #expect(controller.followButton?.state == .off)
        #expect(controller.refreshButton?.isEnabled == true)
    }

    @Test func testEnablingFollowScrollsRealTextViewToEnd() async throws {
        let content = (1...200).map { "line \($0)" }.joined(separator: "\n")
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(
            content: content,
            nextOffset: Int64(content.utf8.count),
            size: Int64(content.utf8.count)
        )
        var scrollCount = 0
        let controller = makeController(client, scrollToEnd: { scrollCount += 1 })
        await controller.show(instanceId: "engine-1").value
        let scrollView = try scrollView(for: controller)
        let textView = try textView(for: controller)
        if let textContainer = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: textContainer)
        }
        #expect(textView.bounds.height > scrollView.contentView.bounds.height)

        controller.toggleFollowing()

        #expect(scrollCount == 1)
        #expect(abs(textView.visibleRect.maxY - textView.bounds.maxY) < 2)
        controller.toggleFollowing()
    }

    @Test func testWindowResizeUpdatesWrapping() async throws {
        let content = Array(repeating: "wrap ", count: 200).joined()
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(
            content: content,
            nextOffset: Int64(content.utf8.count),
            size: Int64(content.utf8.count)
        )
        let controller = makeController(client)
        await controller.show(instanceId: "engine-1").value
        let window = try #require(controller.window)
        let scrollView = try scrollView(for: controller)
        let textView = try textView(for: controller)

        func resize(to width: CGFloat) {
            window.setContentSize(NSSize(width: width, height: 480))
            window.contentView?.layoutSubtreeIfNeeded()
            scrollView.layoutSubtreeIfNeeded()
        }

        func usedHeight() -> CGFloat {
            guard let textContainer = textView.textContainer,
                  let layoutManager = textView.layoutManager else { return 0 }
            layoutManager.ensureLayout(for: textContainer)
            return layoutManager.usedRect(for: textContainer).height
        }

        let initialHeight = usedHeight()
        let initialWidth = textView.textContainer?.containerSize.width ?? 0

        resize(to: 480)
        let narrowHeight = usedHeight()
        let narrowWidth = textView.textContainer?.containerSize.width ?? 0

        #expect(narrowWidth < initialWidth)
        #expect(abs(narrowWidth - scrollView.contentSize.width) < 2)
        #expect(narrowHeight > initialHeight)
        #expect(textView.string == content)

        resize(to: 900)
        let wideHeight = usedHeight()
        let wideWidth = textView.textContainer?.containerSize.width ?? 0

        #expect(wideWidth > narrowWidth)
        #expect(abs(wideWidth - scrollView.contentSize.width) < 2)
        #expect(wideHeight < narrowHeight)
        #expect(textView.string == content)
    }

    @Test func testWindowDidResizeUsesCurrentClipWidth() async throws {
        let content = Array(repeating: "wrap ", count: 200).joined()
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(
            content: content,
            nextOffset: Int64(content.utf8.count),
            size: Int64(content.utf8.count)
        )
        let controller = makeController(client)
        await controller.show(instanceId: "engine-1").value
        let window = try #require(controller.window)
        let scrollView = try scrollView(for: controller)
        let textView = try textView(for: controller)

        func resizeWindow(to width: CGFloat) {
            window.setContentSize(NSSize(width: width, height: window.frame.height))
            window.contentView?.layoutSubtreeIfNeeded()
            scrollView.layoutSubtreeIfNeeded()
            controller.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))
        }

        func usedHeight() -> CGFloat {
            guard let textContainer = textView.textContainer,
                  let layoutManager = textView.layoutManager else { return 0 }
            layoutManager.ensureLayout(for: textContainer)
            return layoutManager.usedRect(for: textContainer).height
        }

        let initialHeight = usedHeight()
        resizeWindow(to: 480)
        let narrowHeight = usedHeight()
        let expectedNarrowWidth = max(
            0,
            scrollView.contentSize.width - textView.textContainerInset.width * 2
        )

        #expect(abs(textView.frame.width - scrollView.contentSize.width) < 2)
        #expect(abs((textView.textContainer?.size.width ?? 0) - expectedNarrowWidth) < 2)
        #expect(narrowHeight > initialHeight)
        #expect(textView.string == content)

        resizeWindow(to: 900)
        let wideHeight = usedHeight()
        let expectedWideWidth = max(
            0,
            scrollView.contentSize.width - textView.textContainerInset.width * 2
        )

        #expect(abs(textView.frame.width - scrollView.contentSize.width) < 2)
        #expect(abs((textView.textContainer?.size.width ?? 0) - expectedWideWidth) < 2)
        #expect(wideHeight < narrowHeight)
        #expect(textView.isHorizontallyResizable == false)
        #expect(textView.autoresizingMask.contains(.width))
        #expect(textView.string == content)
    }

    @Test func testFollowAppendAfterResizeUsesCurrentWidth() async throws {
        let initialContent = "initial " + Array(repeating: "wrap ", count: 200).joined()
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(
            content: initialContent,
            nextOffset: Int64(initialContent.utf8.count),
            size: Int64(initialContent.utf8.count)
        )
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        let window = try #require(controller.window)
        let scrollView = try scrollView(for: controller)
        let textView = try textView(for: controller)
        var appendedContent = ""
        client.logOffsetHandler = { _, offset in
            guard !appendedContent.isEmpty else {
                return LogsResponse(content: "", nextOffset: offset, size: offset)
            }
            let content = appendedContent
            appendedContent = ""
            return LogsResponse(
                content: content,
                nextOffset: offset + Int64(content.utf8.count),
                size: offset + Int64(content.utf8.count)
            )
        }

        func resize(to width: CGFloat) {
            window.setContentSize(NSSize(width: width, height: 480))
            window.contentView?.layoutSubtreeIfNeeded()
            scrollView.layoutSubtreeIfNeeded()
        }

        let initialWidth = textView.textContainer?.containerSize.width ?? 0
        controller.toggleFollowing()

        resize(to: 480)
        appendedContent = " narrow " + Array(repeating: "wrap ", count: 200).joined()
        await waitUntil { controller.logText.contains("narrow") }
        let narrowWidth = textView.textContainer?.containerSize.width ?? 0

        #expect(narrowWidth < initialWidth)
        #expect(
            abs(narrowWidth - scrollView.contentSize.width) < 2,
            "container \(narrowWidth), clip \(scrollView.contentSize.width), text \(textView.bounds.width), horizontal \(textView.isHorizontallyResizable)"
        )

        resize(to: 900)
        appendedContent = " wide " + Array(repeating: "wrap ", count: 200).joined()
        await waitUntil { controller.logText.contains("wide") }
        let wideWidth = textView.textContainer?.containerSize.width ?? 0

        #expect(wideWidth > narrowWidth)
        #expect(abs(wideWidth - scrollView.contentSize.width) < 2)
        #expect(textView.isHorizontallyResizable == false)
        #expect(controller.logText.contains("narrow"))
        #expect(controller.logText.contains("wide"))
        controller.toggleFollowing()
    }

    @Test func testIncrementalAppendPreservesTextAttributes() async throws {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        let textView = try textView(for: controller)
        textView.textStorage?.addAttribute(
            .backgroundColor,
            value: NSColor.red,
            range: NSRange(location: 0, length: 1)
        )
        var didAppend = false
        client.logOffsetHandler = { _, offset in
            if !didAppend {
                didAppend = true
                return LogsResponse(content: " more", nextOffset: offset + 5, size: offset + 5)
            }
            return LogsResponse(content: "", nextOffset: offset, size: offset)
        }

        controller.toggleFollowing()
        await waitUntil { controller.logText == "first more" }
        controller.toggleFollowing()

        let attribute = textView.textStorage?.attribute(
            .backgroundColor,
            at: 0,
            effectiveRange: nil
        ) as? NSColor
        #expect(attribute == NSColor.red)
        #expect(textView.string == "first more")
    }

    @Test func testEmptyFollowResponsesPreserveTextAndScrollPosition() async throws {
        let content = (1...100).map { "line \($0)" }.joined(separator: "\n")
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(
            content: content,
            nextOffset: Int64(content.utf8.count),
            size: Int64(content.utf8.count)
        )
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        let scrollView = try scrollView(for: controller)
        let textView = try textView(for: controller)
        textView.textStorage?.addAttribute(
            .backgroundColor,
            value: NSColor.red,
            range: NSRange(location: 0, length: 1)
        )
        client.logOffsetHandler = { _, offset in
            LogsResponse(content: "", nextOffset: offset, size: offset)
        }

        controller.toggleFollowing()
        let settledOrigin = scrollView.contentView.bounds.origin
        let settledVisibleRect = textView.visibleRect
        await waitUntil { client.logOffsetRequests.count >= 2 }
        try await Task.sleep(nanoseconds: 20_000_000)
        controller.toggleFollowing()

        #expect(scrollView.contentView.bounds.origin == settledOrigin)
        #expect(textView.visibleRect == settledVisibleRect)
        #expect(textView.string == controller.logText)
        let attribute = textView.textStorage?.attribute(
            .backgroundColor,
            at: 0,
            effectiveRange: nil
        ) as? NSColor
        #expect(attribute == NSColor.red)
    }

    @Test func testFollowingAppendsWithSuccessiveOffsetsAndScrolls() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        var scrollCount = 0
        let controller = makeController(
            client,
            followingIntervalNanoseconds: 5_000_000,
            scrollToEnd: { scrollCount += 1 }
        )
        await controller.show(instanceId: "engine-1").value
        var returnedEmpty = false
        client.logOffsetHandler = { _, offset in
            switch offset {
            case 5:
                return LogsResponse(content: " two", nextOffset: 9, size: 9)
            case 9 where !returnedEmpty:
                returnedEmpty = true
                return LogsResponse(content: "", nextOffset: 9, size: 9)
            case 9:
                return LogsResponse(content: " three", nextOffset: 15, size: 15)
            default:
                return LogsResponse(content: "", nextOffset: 15, size: 15)
            }
        }

        controller.toggleFollowing()
        await waitUntil {
            controller.logText == "first two three" && client.logOffsetRequests.count >= 3
        }
        controller.toggleFollowing()

        #expect(controller.logText == "first two three")
        let offsets = client.logOffsetRequests.map { $0.offset }
        #expect(Array(offsets.prefix(3)) == [5, 9, 9])
        #expect(scrollCount == 3, "enabling and the two non-empty responses scroll; empty responses do not")
    }

    @Test func testFollowingReplacesStaleContentAndUsesNewOffset() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "old", nextOffset: 3, size: 3)
        var scrollCount = 0
        let controller = makeController(
            client,
            followingIntervalNanoseconds: 5_000_000,
            scrollToEnd: { scrollCount += 1 }
        )
        await controller.show(instanceId: "engine-1").value
        client.logOffsetHandler = { _, offset in
            if offset == 3 {
                return LogsResponse(
                    content: "replacement",
                    nextOffset: 11,
                    size: 11,
                    staleOffset: true
                )
            }
            return LogsResponse(content: "", nextOffset: 11, size: 11)
        }

        controller.toggleFollowing()
        await waitUntil {
            controller.logText == "replacement" && client.logOffsetRequests.count >= 2
        }
        controller.toggleFollowing()

        #expect(controller.logText == "replacement")
        let offsets = client.logOffsetRequests.map { $0.offset }
        #expect(Array(offsets.prefix(2)) == [3, 11])
        #expect(scrollCount == 2)
    }

    @Test func testEmptyStaleReplacementAnnouncesLogsUpdated() async {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "old", nextOffset: 3, size: 3)
        let controller = LogWindowController(
            client: client,
            openWindow: { _ in },
            followingIntervalNanoseconds: 5_000_000,
            scrollToEnd: nil,
            announce: { announcements.append($0) }
        )
        defer { controller.window?.close() }
        await controller.show(instanceId: "engine-1").value
        client.logOffsetHandler = { _, offset in
            LogsResponse(content: "", nextOffset: offset, size: offset, staleOffset: true)
        }

        controller.toggleFollowing()
        await waitUntil { controller.logText.isEmpty && !client.logOffsetRequests.isEmpty }
        controller.toggleFollowing()

        #expect(announcements.last == "Logs updated.")
    }

    @Test func testFollowingEstablishesBaselineWhenCursorIsUnavailable() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "", nextOffset: 0, size: 0, missing: true)
        var scrollCount = 0
        let controller = makeController(
            client,
            followingIntervalNanoseconds: 5_000_000,
            scrollToEnd: { scrollCount += 1 }
        )
        await controller.show(instanceId: "engine-1").value
        client.logResponse = LogsResponse(content: "recovered", nextOffset: 8, size: 8)
        client.logOffsetHandler = { _, offset in
            LogsResponse(content: "", nextOffset: offset, size: offset)
        }

        controller.toggleFollowing()
        await waitUntil { controller.logText == "recovered" }
        controller.toggleFollowing()

        #expect(controller.logText == "recovered")
        #expect(client.logRequests.count - client.logOffsetRequests.count == 2)
        #expect(scrollCount == 2)
    }

    @Test func testFollowingDoesNotOverlapSlowRequests() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 1_000_000)
        await controller.show(instanceId: "engine-1").value
        var activeRequests = 0
        var maximumActiveRequests = 0
        client.logOffsetHandler = { _, offset in
            activeRequests += 1
            maximumActiveRequests = max(maximumActiveRequests, activeRequests)
            try? await Task.sleep(nanoseconds: 20_000_000)
            activeRequests -= 1
            return LogsResponse(content: "", nextOffset: offset, size: offset)
        }

        controller.toggleFollowing()
        await waitUntil { client.logOffsetRequests.count >= 3 }
        controller.toggleFollowing()

        #expect(maximumActiveRequests == 1)
    }

    @Test func testDisablingFollowingStopsRequestsAndRestoresRefresh() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        client.logOffsetHandler = { _, offset in
            LogsResponse(content: "", nextOffset: offset, size: offset)
        }

        controller.toggleFollowing()
        await waitUntil { !client.logOffsetRequests.isEmpty }
        controller.toggleFollowing()
        let requestCount = client.logOffsetRequests.count
        try? await Task.sleep(nanoseconds: 30_000_000)

        #expect(client.logOffsetRequests.count == requestCount)
        #expect(!controller.isFollowing)
        #expect(controller.refreshButton?.isEnabled == true)
    }

    @Test func testWindowCloseStopsFollowing() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        client.logOffsetHandler = { _, offset in
            LogsResponse(content: "", nextOffset: offset, size: offset)
        }

        controller.toggleFollowing()
        await waitUntil { !client.logOffsetRequests.isEmpty }
        #expect(controller.window?.delegate === controller)
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: controller.window))
        let requestCount = client.logOffsetRequests.count
        try? await Task.sleep(nanoseconds: 30_000_000)

        #expect(client.logOffsetRequests.count == requestCount)
        #expect(!controller.isFollowing)
        #expect(controller.refreshButton?.isEnabled == true)
    }

    @Test func testNewSelectionCancelsFollowingAndIgnoresLateResponse() async {
        let client = FakeDaemonClient()
        client.logHandler = { id in
            LogsResponse(content: id, nextOffset: 3, size: 3)
        }
        client.logOffsetHandler = { _, _ in
            try? await Task.sleep(nanoseconds: 100_000_000)
            return LogsResponse(content: "-late", nextOffset: 8, size: 8)
        }
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "old").value

        controller.toggleFollowing()
        await waitUntil { !client.logOffsetRequests.isEmpty }
        await controller.show(instanceId: "new").value
        let requestCount = client.logOffsetRequests.count
        try? await Task.sleep(nanoseconds: 150_000_000)

        #expect(controller.currentInstanceID == "new")
        #expect(controller.logText == "new")
        #expect(!controller.isFollowing)
        #expect(controller.refreshButton?.isEnabled == true)
        #expect(client.logOffsetRequests.count == requestCount)
    }

    @Test func testNewSelectionIgnoresLateFullFollowResponse() async {
        let client = FakeDaemonClient()
        var oldLoads = 0
        client.logHandler = { id in
            if id == "old" {
                oldLoads += 1
                if oldLoads > 1 {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    return LogsResponse(content: "old-late", nextOffset: 8, size: 8)
                }
                return LogsResponse(content: "", nextOffset: 0, size: 0, missing: true)
            }
            return LogsResponse(content: "new", nextOffset: 3, size: 3)
        }
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "old").value

        controller.toggleFollowing()
        await waitUntil { oldLoads >= 2 }
        await controller.show(instanceId: "new").value
        try? await Task.sleep(nanoseconds: 150_000_000)

        #expect(controller.logText == "new")
        #expect(controller.errorMessage == nil)
        #expect(!controller.isFollowing)
        #expect(oldLoads == 2)
    }

    @Test func testNewSelectionIgnoresLateFollowFailure() async {
        let client = FakeDaemonClient()
        client.logHandler = { id in
            LogsResponse(content: id, nextOffset: 3, size: 3)
        }
        client.logOffsetHandler = { _, _ in
            try? await Task.sleep(nanoseconds: 100_000_000)
            throw LogFailure(message: "late-follow-secret")
        }
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "old").value

        controller.toggleFollowing()
        await waitUntil { !client.logOffsetRequests.isEmpty }
        await controller.show(instanceId: "new").value
        try? await Task.sleep(nanoseconds: 150_000_000)

        #expect(controller.logText == "new")
        #expect(controller.errorMessage == nil)
        #expect(controller.logText.contains("late-follow-secret") == false)
    }

    @Test func testMissingLogStopsFollowing() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        client.logOffsetHandler = { _, _ in
            LogsResponse(content: "", nextOffset: 0, size: 0, missing: true)
        }

        controller.toggleFollowing()
        await waitUntil { controller.missingLog && !controller.isFollowing }
        let requestCount = client.logOffsetRequests.count
        try? await Task.sleep(nanoseconds: 30_000_000)

        #expect(controller.logText.contains("No log exists"))
        #expect(controller.refreshButton?.isEnabled == true)
        #expect(client.logOffsetRequests.count == requestCount)
    }

    @Test func testMissingLogDuringFullFollowRequestStopsFollowing() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "", nextOffset: 0, size: 0, missing: true)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value

        controller.toggleFollowing()
        await waitUntil { !controller.isFollowing && client.logRequests.count >= 2 }

        #expect(controller.missingLog)
        #expect(controller.logText.contains("No log exists"))
        #expect(controller.refreshButton?.isEnabled == true)
        #expect(client.logOffsetRequests.isEmpty)
        #expect(client.logRequests.count == 2)
    }

    @Test func testFollowFailureStopsWithSanitisedMessage() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        let secret = "follow-error-secret"
        client.logError = LogFailure(message: secret)

        controller.toggleFollowing()
        await waitUntil { !controller.isFollowing && controller.errorMessage != nil }
        let requestCount = client.logOffsetRequests.count
        try? await Task.sleep(nanoseconds: 30_000_000)

        #expect(controller.errorMessage == DaemonClientError.transportFailure.localizedDescription)
        #expect(controller.logText.contains(secret) == false)
        #expect(controller.refreshButton?.isEnabled == true)
        #expect(client.logOffsetRequests.count == requestCount)
    }

    @Test func testFollowCancellationRestoresManualControl() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = makeController(client, followingIntervalNanoseconds: 5_000_000)
        await controller.show(instanceId: "engine-1").value
        client.logOffsetHandler = { _, _ in throw CancellationError() }

        controller.toggleFollowing()
        await waitUntil { !controller.isFollowing && !client.logOffsetRequests.isEmpty }

        #expect(controller.logText == "first")
        #expect(controller.errorMessage == nil)
        #expect(controller.refreshButton?.isEnabled == true)
    }

    @Test func testMissingLogHasDistinctMessage() async {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "", nextOffset: 0, size: 0, missing: true)
        let controller = makeController(client)

        await controller.show(instanceId: "engine-1").value

        #expect(controller.missingLog)
        #expect(controller.logText.contains("No log exists"))
    }

    @Test func testFailureDoesNotExposeErrorDetails() async {
        let client = FakeDaemonClient()
        let secret = "secret-log-diagnostic"
        client.logError = LogFailure(message: secret)
        let controller = makeController(client)

        await controller.show(instanceId: "engine-1").value

        #expect(controller.errorMessage == DaemonClientError.transportFailure.localizedDescription)
        #expect(controller.logText.contains(secret) == false)
        #expect(controller.window?.title.contains(secret) != true)
    }

    @Test func testDaemonFailureUsesSafeLocalizedDiagnostic() async {
        let client = FakeDaemonClient()
        let secret = "daemon-response-secret"
        client.logError = DaemonClientError.httpStatus(503, secret)
        let controller = makeController(client)

        await controller.show(instanceId: "engine-1").value

        #expect(controller.errorMessage == DaemonClientError.httpStatus(503, "").localizedDescription)
        #expect(controller.logText.contains("503"))
        #expect(controller.logText.contains(secret) == false)
    }

    @Test func testNewSelectionIgnoresLateResponse() async {
        let client = FakeDaemonClient()
        client.logHandler = { id in
            if id == "old" {
                try? await Task.sleep(nanoseconds: 100_000_000)
                return LogsResponse(content: "old", nextOffset: 3, size: 3)
            }
            return LogsResponse(content: "new", nextOffset: 3, size: 3)
        }
        let controller = makeController(client)

        let first = controller.show(instanceId: "old")
        let second = controller.show(instanceId: "new")
        await first.value
        await second.value

        #expect(controller.currentInstanceID == "new")
        #expect(controller.logText == "new")
    }

    @Test func testClientReplacementIgnoresLateResponseAndReloadUsesNewClient() async throws {
        let oldClient = FakeDaemonClient()
        oldClient.logHandler = { _ in
            try? await Task.sleep(nanoseconds: 50_000_000)
            return LogsResponse(content: "old-connection", nextOffset: 3, size: 3)
        }
        let newClient = FakeDaemonClient()
        newClient.logResponse = LogsResponse(content: "new-connection", nextOffset: 3, size: 3)
        let controller = LogWindowController(
            client: oldClient,
            openWindow: { _ in }
        )
        defer { controller.window?.close() }

        let first = controller.show(instanceId: "engine-1")
        controller.updateClient(newClient)
        await first.value
        #expect(controller.logText == "Connection changed. Refresh to reload logs.")
        #expect(controller.errorMessage == nil)
        #expect(oldClient.logRequests == ["engine-1"])

        await controller.refresh().value
        #expect(controller.logText == "new-connection")
        #expect(newClient.logRequests == ["engine-1"])
    }

    @Test func testClientReplacementIgnoresLateError() async throws {
        let oldClient = FakeDaemonClient()
        let secret = "old-connection-secret"
        oldClient.logHandler = { _ in
            try? await Task.sleep(nanoseconds: 50_000_000)
            throw LogFailure(message: secret)
        }
        let controller = LogWindowController(
            client: oldClient,
            openWindow: { _ in }
        )
        defer { controller.window?.close() }

        let first = controller.show(instanceId: "engine-1")
        controller.updateClient(FakeDaemonClient())
        await first.value
        #expect(controller.logText == "Connection changed. Refresh to reload logs.")
        #expect(controller.errorMessage == nil)
        #expect(controller.logText.contains(secret) == false)
    }

    @Test func testLogWindowLayoutAndAccessibility() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "output", nextOffset: 6, size: 6)
        let controller = LogWindowController(
            client: client,
            openWindow: { _ in },
            announce: { announcements.append($0) }
        )
        defer { controller.window?.close() }
        await controller.show(instanceId: "engine-secret").value
        let window = try #require(controller.window)
        let scroll = try #require(controller.scrollView)
        let refresh = try #require(controller.refreshButton)
        let follow = try #require(controller.followButton)
        let text = try #require(controller.textView)

        #expect(window.minSize == NSSize(width: 480, height: 320))
        #expect(text.accessibilityRole() == .textArea)
        #expect(text.accessibilityLabel() == "Engine logs")
        #expect(refresh.accessibilityLabel() == "Refresh logs")
        #expect(refresh.refusesFirstResponder == false)
        #expect(follow.accessibilityLabel() == "Follow logs")
        #expect(follow.refusesFirstResponder == false)
        #expect(announcements == ["Loading logs.", "Logs loaded."])
        #expect(announcements.joined(separator: " ").contains("engine-secret") == false)

        for size in [NSSize(width: 480, height: 320), NSSize(width: 900, height: 600)] {
            window.setFrame(NSRect(x: 0, y: 0, width: size.width, height: size.height), display: true)
            window.layoutIfNeeded()
            let content = try #require(window.contentView)
            #expect(abs(scroll.frame.minX - 20) < 1)
            #expect(abs(scroll.frame.maxX - (content.frame.width - 20)) < 1)
            #expect(abs(follow.frame.minX - 20) < 1)
            #expect(abs(refresh.frame.maxX - (content.frame.width - 20)) < 1)
            #expect(follow.frame.maxX <= refresh.frame.minX - 11)
            #expect(refresh.frame.width < 200)
            #expect(follow.frame.width < 200)
            #expect(abs((scroll.frame.minY - refresh.frame.maxY) - 12) < 1, "scroll: \(scroll.frame), refresh: \(refresh.frame)")
            #expect(scroll.frame.height > 0)
        }

        client.logResponse = LogsResponse(content: "", nextOffset: 0, size: 0, missing: true)
        await controller.refresh().value
        #expect(announcements.last == "No log exists for this instance.")
        let secret = "secret-log-diagnostic"
        client.logError = LogFailure(message: secret)
        await controller.refresh().value
        #expect(announcements.last == DaemonClientError.transportFailure.localizedDescription)
        #expect(announcements.last?.contains(secret) == false)
    }

    @Test func testLogFocusNavigationAndRefreshKeyboardActivation() async throws {
        let client = FakeDaemonClient()
        client.logResponse = LogsResponse(content: "first", nextOffset: 5, size: 5)
        let controller = LogWindowController(
            client: client,
            openWindow: { _ in },
            announce: { _ in }
        )
        defer { controller.window?.close() }
        await controller.show(instanceId: "engine-1").value
        let window = try #require(controller.window)
        let text = try #require(controller.textView)
        let refresh = try #require(controller.refreshButton)
        let follow = try #require(controller.followButton)
        let scroll = try #require(controller.scrollView)
        #expect(window.firstResponder === text)
        #expect(window.makeFirstResponder(refresh))
        #expect(window.firstResponder === refresh)
        #expect(refresh.keyEquivalent == "r")
        #expect(refresh.keyEquivalentModifierMask == .command)

        client.logResponse = LogsResponse(content: "second", nextOffset: 6, size: 6)
        let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "r",
            charactersIgnoringModifiers: "r",
            isARepeat: false,
            keyCode: 15
        )!
        #expect(window.performKeyEquivalent(with: event))
        for _ in 0..<20 {
            if client.logRequests.count == 2 { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(client.logRequests.count == 2)
        #expect(controller.logText == "second")

        let order = try #require(window.contentView?.accessibilityChildrenInNavigationOrder())
        #expect(order.count == 3)
        #expect(order[0] as? NSScrollView === scroll)
        #expect(order[1] as? NSButton === follow)
        #expect(order[2] as? NSButton === refresh)
    }
}
