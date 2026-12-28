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
            scrollToEnd: scrollToEnd
        )
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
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

    @Test func testFollowToggleDisablesAndGuardsRefresh() async {
        let client = FakeDaemonClient()
        let controller = makeController(client)
        await controller.show(instanceId: "engine-1").value

        #expect(controller.followButton?.title == "Follow Logs")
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
        #expect(scrollCount == 2, "empty responses must not scroll or change the text")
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
        #expect(scrollCount == 1)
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
}
