import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

@Suite(.serialized)
@MainActor
struct SettingsWindowControllerTests {
    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "SpinloopDesktopSettingsTests-\(UUID().uuidString)")!
    }

    @Test func testNativeFieldsSaveOnlyNonCredentialPaths() {
        let defaults = defaults()
        var applied: DaemonConnectionSettings?
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/environment-config"],
            apply: { applied = $0 },
            openWindow: { _ in }
        )
        controller.show()

        #expect(controller.window?.title == "Spinloop Settings")
        #expect(controller.cliPathField != nil)
        #expect(controller.configurationDirectoryField != nil)
        #expect(controller.socketPathField != nil)
        #expect(controller.daemonURLField != nil)
        controller.cliPathField?.stringValue = "/opt/homebrew/bin/spinloop"
        controller.configurationDirectoryField?.stringValue = "/tmp/new-config"
        controller.socketPathField?.stringValue = "/tmp/new-daemon.sock"
        controller.daemonURLField?.stringValue = ""

        #expect(controller.save())
        #expect(applied?.cliPath == "/opt/homebrew/bin/spinloop")
        #expect(applied?.configurationDirectory == "/tmp/new-config")
        #expect(applied?.socketPath == "/tmp/new-daemon.sock")
        #expect(applied?.daemonURL == "")
        #expect(defaults.string(forKey: AppSettings.cliPathKey) == "/opt/homebrew/bin/spinloop")
        #expect(defaults.string(forKey: AppSettings.configDirectoryKey) == "/tmp/new-config")
        #expect(defaults.string(forKey: AppSettings.socketPathKey) == "/tmp/new-daemon.sock")
        #expect(defaults.string(forKey: AppSettings.daemonURLKey) == "")
        #expect(defaults.object(forKey: "SPINLOOP_API_TOKEN") == nil)
    }

    @Test func testInvalidSettingsAreSanitisedAndNotApplied() {
        let defaults = defaults()
        var applyCount = 0
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: [:],
            apply: { _ in applyCount += 1 },
            openWindow: { _ in }
        )
        controller.show()
        controller.daemonURLField?.stringValue = "http://daemon.example.com:4242"

        #expect(!controller.save())
        #expect(applyCount == 0)
        #expect(controller.errorMessage?.contains("HTTPS") == true)
        #expect(defaults.object(forKey: AppSettings.daemonURLKey) == nil)
    }
}
