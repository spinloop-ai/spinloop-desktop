import Foundation
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private struct AboutFailure: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@Suite(.serialized)
@MainActor
struct AboutWindowControllerTests {
    private func makeController(
        _ client: FakeDaemonClient,
        version: String = "test-version",
        openURL: @escaping (URL) -> Void = { _ in }
    ) -> AboutWindowController {
        AboutWindowController(
            client: client,
            versionProvider: { version },
            openWindow: { _ in },
            openURL: openURL
        )
    }

    @Test func testShowDisplaysDesktopVersionAndDaemonVersion() async {
        let client = FakeDaemonClient()
        client.pingResponse = PingResponse(status: "ok", version: "2.0.0")
        let controller = makeController(client)

        await controller.show().value

        #expect(controller.window?.title == "About Spinloop Desktop")
        #expect(controller.desktopVersion == "test-version")
        #expect(controller.desktopVersionField?.stringValue == "test-version")
        #expect(controller.daemonVersion == "2.0.0")
        #expect(controller.daemonVersionField?.stringValue == "2.0.0")
        #expect(controller.errorMessage == nil)
        #expect(client.pingCount == 1)
    }

    @Test func testFailureLeavesDesktopMetadataAndRedactsDetails() async {
        let client = FakeDaemonClient()
        let secret = "secret-about-diagnostic"
        client.pingError = AboutFailure(message: secret)
        let controller = makeController(client)

        await controller.show().value

        #expect(controller.desktopVersion == "test-version")
        #expect(controller.daemonVersion == MenuPresentation.unavailable)
        #expect(controller.errorMessage == DaemonClientError.transportFailure.localizedDescription)
        #expect(controller.errorField?.stringValue.contains(secret) != true)
        #expect(controller.daemonVersionField?.stringValue == MenuPresentation.unavailable)
    }

    @Test func testMalformedPingResponseIsUnavailable() async {
        let client = FakeDaemonClient()
        client.pingResponse = PingResponse(status: "error", version: "not-a-version")
        let controller = makeController(client)

        await controller.show().value

        #expect(controller.daemonVersion == MenuPresentation.unavailable)
        #expect(controller.errorMessage == DaemonClientError.invalidResponse("").localizedDescription)
        #expect(controller.desktopVersion == "test-version")
    }

    @Test func testNewOpeningIgnoresLateResponse() async {
        let client = FakeDaemonClient()
        var call = 0
        client.pingHandler = {
            call += 1
            if call == 1 {
                try await Task.sleep(nanoseconds: 100_000_000)
                return PingResponse(status: "ok", version: "old")
            }
            return PingResponse(status: "ok", version: "new")
        }
        let controller = makeController(client)

        let first = controller.show()
        let second = controller.show()
        await first.value
        await second.value

        #expect(controller.daemonVersion == "new")
        #expect(client.pingCount == 2)
    }

    @Test func testWebsiteButtonOpensSpinloopWebsite() async {
        let client = FakeDaemonClient()
        var openedURL: URL?
        let controller = makeController(client, openURL: { openedURL = $0 })

        await controller.show().value
        controller.openWebsite()

        #expect(controller.websiteButton?.title == "spinloop.ai")
        #expect(openedURL == URL(string: "https://spinloop.ai"))
    }
}
