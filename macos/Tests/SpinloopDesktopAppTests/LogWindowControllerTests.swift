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
    private func makeController(_ client: FakeDaemonClient) -> LogWindowController {
        LogWindowController(client: client, openWindow: { _ in })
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
