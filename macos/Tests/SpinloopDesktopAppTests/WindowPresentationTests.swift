import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp

@Suite(.serialized)
@MainActor
struct WindowPresentationTests {
    @Test func testPresentationActivatesBeforeOrderingWindow() {
        var events: [String] = []
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "Test window"
        let presentation = WindowPresentation(
            activate: { events.append("activate") },
            orderFront: { window in events.append("front:\(window.title)") }
        )

        presentation.present(window)

        #expect(events == ["activate", "front:Test window"])
    }

    @Test func testSettingsReusesWindowWhenPresentedAgain() throws {
        var presentedWindows: [NSWindow] = []
        let presentation = WindowPresentation(
            activate: { },
            orderFront: { presentedWindows.append($0) }
        )
        let controller = SettingsWindowController(
            defaults: UserDefaults(suiteName: "SpinloopDesktopWindowTests-\(UUID().uuidString)")!,
            environment: [:],
            apply: { _ in },
            windowPresentation: presentation
        )

        controller.show()
        controller.show()

        let window = try #require(controller.window)
        #expect(presentedWindows.count == 2)
        #expect(presentedWindows[0] === window)
        #expect(presentedWindows[1] === window)
    }

    @Test func testLogsReusesWindowWhenPresentedAgain() async throws {
        var presentedWindows: [NSWindow] = []
        let presentation = WindowPresentation(
            activate: { },
            orderFront: { presentedWindows.append($0) }
        )
        let controller = LogWindowController(
            client: FakeDaemonClient(),
            windowPresentation: presentation
        )

        await controller.show(instanceId: "one").value
        await controller.show(instanceId: "one").value

        let window = try #require(controller.window)
        #expect(presentedWindows.count == 2)
        #expect(presentedWindows[0] === window)
        #expect(presentedWindows[1] === window)
    }

    @Test func testMenuControllerSharesWindowPresentation() async throws {
        var presentations = 0
        let presentation = WindowPresentation(
            activate: { },
            orderFront: { _ in presentations += 1 }
        )
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            windowPresentation: presentation
        )

        controller.settingsWindowController?.show()
        await controller.logWindowController?.show(instanceId: "one").value
        await controller.aboutWindowController?.show().value

        #expect(presentations == 3)
    }

    @Test func testAboutReusesWindowWhenPresentedAgain() async throws {
        var presentedWindows: [NSWindow] = []
        let presentation = WindowPresentation(
            activate: { },
            orderFront: { presentedWindows.append($0) }
        )
        let controller = AboutWindowController(
            client: FakeDaemonClient(),
            versionProvider: { "test" },
            windowPresentation: presentation,
            openURL: { _ in }
        )

        await controller.show().value
        await controller.show().value

        let window = try #require(controller.window)
        #expect(presentedWindows.count == 2)
        #expect(presentedWindows[0] === window)
        #expect(presentedWindows[1] === window)
    }
}
