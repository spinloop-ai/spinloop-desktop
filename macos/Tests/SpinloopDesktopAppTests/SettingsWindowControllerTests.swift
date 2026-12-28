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
        defaults.set("", forKey: AppSettings.daemonURLKey)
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

    @Test func testUnsetFieldsShowDefaultsAsPlaceholdersWithoutPersistingThem() {
        let defaults = defaults()
        var applied: DaemonConnectionSettings?
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/environment-config"],
            apply: { applied = $0 },
            openWindow: { _ in },
            cliDiscovery: { _ in "/opt/test/spinloop" }
        )
        controller.show()

        #expect(controller.cliPathField?.stringValue == "")
        #expect(controller.configurationDirectoryField?.stringValue == "")
        #expect(controller.socketPathField?.stringValue == "")
        #expect(controller.daemonURLField?.stringValue == "")
        #expect(controller.cliPathField?.placeholderString == "/opt/test/spinloop")
        #expect(controller.configurationDirectoryField?.placeholderString == "/tmp/environment-config")
        #expect(controller.socketPathField?.placeholderString == "/tmp/environment-config/daemon/spinloop.sock")
        #expect(controller.daemonURLField?.placeholderString == "UDS (default)")

        #expect(controller.save())
        #expect(applied?.cliPath == nil)
        #expect(applied?.configurationDirectory == nil)
        #expect(applied?.socketPath == nil)
        #expect(applied?.daemonURL == nil)
        #expect(defaults.object(forKey: AppSettings.cliPathKey) == nil)
        #expect(defaults.object(forKey: AppSettings.configDirectoryKey) == nil)
        #expect(defaults.object(forKey: AppSettings.socketPathKey) == nil)
        #expect(defaults.object(forKey: AppSettings.daemonURLKey) == nil)
    }

    @Test func testEnvironmentDaemonURLRemainsAnUnpersistedPlaceholder() {
        let defaults = defaults()
        let environmentURL = "https://daemon.example.com:4242"
        var applied: DaemonConnectionSettings?
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: ["SPINLOOP_DAEMON_URL": environmentURL],
            apply: { applied = $0 },
            openWindow: { _ in }
        )
        controller.show()

        #expect(controller.daemonURLField?.stringValue == "")
        #expect(controller.daemonURLField?.placeholderString == environmentURL)
        #expect(controller.save())
        #expect(applied?.daemonURL == environmentURL)
        #expect(defaults.object(forKey: AppSettings.daemonURLKey) == nil)
    }

    @Test func testExplicitValuesSuppressDefaultPlaceholders() {
        let defaults = defaults()
        defaults.set("/tmp/explicit-config", forKey: AppSettings.configDirectoryKey)
        defaults.set("https://daemon.example.com:4242", forKey: AppSettings.daemonURLKey)
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/environment-config"],
            apply: { _ in },
            openWindow: { _ in }
        )
        controller.show()

        #expect(controller.configurationDirectoryField?.stringValue == "/tmp/explicit-config")
        #expect(controller.configurationDirectoryField?.placeholderString == "")
        #expect(controller.daemonURLField?.stringValue == "https://daemon.example.com:4242")
        #expect(controller.daemonURLField?.placeholderString == "")
    }

    @Test func testUnavailableCLIDoesNotInventPlaceholder() {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { _ in },
            cliDiscovery: { _ in nil }
        )
        controller.show()
        #expect(controller.cliPathField?.placeholderString == "")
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

    @Test func testTerminalProgramFieldSavesOverrideAndPlaceholder() {
        let defaults = defaults()
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: [:],
            apply: { _ in },
            openWindow: { _ in }
        )
        controller.show()

        #expect(controller.terminalProgramField != nil)
        #expect(controller.terminalProgramField?.stringValue == "")
        #expect(controller.terminalProgramField?.placeholderString == "Auto-detect (Terminal / iTerm2)")

        controller.terminalProgramField?.stringValue = "iTerm2"
        #expect(controller.save())
        #expect(defaults.string(forKey: AppSettings.terminalProgramKey) == "iTerm2")
    }

    @Test func testStoredTerminalProgramPopulatesField() {
        let defaults = defaults()
        defaults.set("Terminal", forKey: AppSettings.terminalProgramKey)
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: [:],
            apply: { _ in },
            openWindow: { _ in }
        )
        controller.show()

        #expect(controller.terminalProgramField?.stringValue == "Terminal")
        #expect(controller.terminalProgramField?.placeholderString == "")
    }

    @Test func testClearingTerminalProgramRemovesOverride() {
        let defaults = defaults()
        defaults.set("iTerm2", forKey: AppSettings.terminalProgramKey)
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: [:],
            apply: { _ in },
            openWindow: { _ in }
        )
        controller.show()
        controller.terminalProgramField?.stringValue = ""

        #expect(controller.save())
        #expect(defaults.object(forKey: AppSettings.terminalProgramKey) == nil)
    }

    @Test func testInvalidTerminalProgramIsRejectedWithoutApplying() {
        let defaults = defaults()
        var applyCount = 0
        let controller = SettingsWindowController(
            defaults: defaults,
            environment: [:],
            apply: { _ in applyCount += 1 },
            openWindow: { _ in }
        )
        controller.show()
        controller.cliPathField?.stringValue = "/opt/homebrew/bin/spinloop"
        controller.terminalProgramField?.stringValue = "WezTerm"

        #expect(!controller.save())
        #expect(applyCount == 0)
        #expect(controller.errorMessage?.contains("Unknown terminal program") == true)
        #expect(defaults.object(forKey: AppSettings.terminalProgramKey) == nil)
        #expect(defaults.object(forKey: AppSettings.cliPathKey) == nil)
    }
}
