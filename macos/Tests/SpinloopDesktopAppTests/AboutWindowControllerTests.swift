import AppKit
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

    @Test func testAboutLayoutHasPrimaryTitleAndAlignedMetadata() async throws {
        let controller = makeController(FakeDaemonClient())
        await controller.show().value
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        let contentView = try #require(window.contentView)
        let content = try #require(descendants(of: contentView).compactMap {
            $0 as? NSStackView
        }.first { $0.orientation == .vertical })
        #expect(content.frame.minY >= WindowLayout.margin)
        let labels = descendants(of: contentView).compactMap { $0 as? NSTextField }
        let title = try #require(labels.first { $0.stringValue == "Spinloop Desktop" })
        let desktopLabel = try #require(labels.first { $0.stringValue == "Desktop version" })

        let titleFont = try #require(title.font)
        let desktopFont = try #require(desktopLabel.font)
        #expect(titleFont.pointSize > desktopFont.pointSize)
        #expect(title.superview === controller.iconView?.superview)

        for (field, labelText) in [
            (controller.desktopVersionField, "Desktop version"),
            (controller.daemonVersionField, "Daemon version")
        ] {
            let field = try #require(field)
            let row = try #require(field.superview as? NSStackView)
            let label = try #require(row.arrangedSubviews.compactMap {
                $0 as? NSTextField
            }.first { $0.stringValue == labelText })
            #expect(abs(label.frame.midY - field.frame.midY) < 1)
        }
    }

    @Test func testAboutDisplaysMatchingIconVariant() async {
        let controller = makeController(FakeDaemonClient())

        await controller.show().value

        #expect(controller.iconView?.image != nil)
        #expect(controller.iconView?.image?.size.width == 64)
        #expect(controller.iconView?.image?.size.height == 64)
        #expect(controller.iconView?.image?.accessibilityDescription == "Spinloop")
        #expect(controller.iconView?.accessibilityLabel() == "Spinloop Desktop app icon")
        #expect(controller.iconView?.accessibilityRole() == .image)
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

    @Test func testDaemonVersionAnnouncementsAreSanitised() async {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.pingResponse = PingResponse(status: "ok", version: "secret-version")
        let controller = AboutWindowController(
            client: client,
            versionProvider: { "test-version" },
            openWindow: { _ in },
            openURL: { _ in },
            announce: { announcements.append($0) }
        )
        await controller.show().value
        #expect(announcements == ["Loading daemon version.", "Daemon version updated."])
        #expect(announcements.joined(separator: " ").contains("secret-version") == false)

        let secret = "secret-about-diagnostic"
        client.pingError = AboutFailure(message: secret)
        await controller.show().value
        #expect(announcements.last == DaemonClientError.transportFailure.localizedDescription)
        #expect(announcements.last?.contains(secret) == false)
        controller.updateClient(nil)
        #expect(announcements.last == "Daemon version unavailable.")
    }

    @Test func testNilClientShowsMetadataAndUnavailableWithoutPing() async {
        let controller = AboutWindowController(
            client: nil,
            versionProvider: { "test-version" },
            openWindow: { _ in },
            openURL: { _ in }
        )

        await controller.show().value

        #expect(controller.window != nil)
        #expect(controller.desktopVersion == "test-version")
        #expect(controller.desktopVersionField?.stringValue == "test-version")
        #expect(controller.daemonVersion == MenuPresentation.unavailable)
        #expect(controller.daemonVersionField?.stringValue == MenuPresentation.unavailable)
        #expect(controller.errorMessage == nil)
    }

    @Test func testWebsiteButtonOpensSpinloopWebsite() async throws {
        let client = FakeDaemonClient()
        var openedURL: URL?
        let controller = makeController(client, openURL: { openedURL = $0 })

        await controller.show().value

        let website = try #require(controller.websiteButton)
        website.performClick(nil)
        #expect(website.title == "spinloop.ai")
        #expect(website.isBordered == false)
        #expect(website.bezelStyle == .regularSquare)
        #expect(website.contentTintColor == .linkColor)
        #expect(website.refusesFirstResponder == false)
        #expect(website.accessibilityRole() == .link)
        #expect(website.accessibilitySubrole() == .textLink)
        #expect(website.accessibilityLabel() == "Spinloop website")
        #expect(website.accessibilityHelp() == "Opens https://spinloop.ai")
        #expect(website.accessibilityURL() == controller.websiteURL)
        let attributes = website.attributedTitle.attributes(at: 0, effectiveRange: nil)
        #expect((attributes[.underlineStyle] as? NSNumber)?.intValue == NSUnderlineStyle.single.rawValue)
        #expect(openedURL == URL(string: "https://spinloop.ai"))
    }

    @Test func testWebsiteFocusNavigationAndAction() async throws {
        var openedURLs: [URL] = []
        let controller = AboutWindowController(
            client: nil,
            versionProvider: { "test-version" },
            openWindow: { _ in },
            openURL: { openedURLs.append($0) }
        )
        await controller.show().value
        let window = try #require(controller.window)
        let website = try #require(controller.websiteButton)
        #expect(window.firstResponder === website)
        #expect(website.keyEquivalent.isEmpty)

        let metadataField = try #require(controller.desktopVersionField)
        #expect(window.makeFirstResponder(metadataField))
        let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: " ",
            charactersIgnoringModifiers: " ",
            isARepeat: false,
            keyCode: 49
        )!
        window.sendEvent(event)
        #expect(openedURLs.isEmpty)

        #expect(window.makeFirstResponder(website))
        // Standard Space delivery requires a running key window; this headless harness
        // routes it to TUINSWindow. Verify that path manually and cover the action here.
        website.performClick(nil)
        #expect(openedURLs == [URL(string: "https://spinloop.ai")])

        let content = try #require(descendants(of: window.contentView!).compactMap {
            $0 as? NSStackView
        }.first { $0.orientation == .vertical })
        let order = try #require(content.accessibilityChildrenInNavigationOrder())
        #expect(order.count == 5)
        #expect(order[3] as? NSStackView === website.superview)
    }

    private func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }
}
