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

        #expect(controller.window?.title == "Spinloop")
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

    @Test func testSettingsActionsUseNativeKeyEquivalents() throws {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { _ in }
        )
        controller.show()
        let window = try #require(controller.window)
        let saveCell = try #require(controller.saveButton?.cell as? NSButtonCell)

        #expect(controller.saveButton?.keyEquivalent == "\r")
        #expect(controller.cancelButton?.keyEquivalent == "\u{1B}")
        #expect(controller.saveButton?.bezelStyle == .rounded)
        #expect(controller.cancelButton?.bezelStyle == .rounded)
        #expect(window.defaultButtonCell === saveCell)
    }

    @Test func testSettingsUsesNativeToolbarPanesAndSessionRestoration() throws {
        let suite = defaults()
        let controller = SettingsWindowController(
            defaults: suite,
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let window = try #require(controller.window)
        let toolbar = try #require(controller.toolbar)
        let item = try #require(controller.destinationToolbarItem)
        let segmented = try #require(controller.destinationSegmentedControl)
        let spinloopPane = try #require(controller.spinloopPane)
        let daemonPane = try #require(controller.daemonPane)
        window.layoutIfNeeded()

        #expect(window.toolbar === toolbar)
        #expect(window.toolbarStyle == .preference)
        #expect(toolbar.allowsUserCustomization == false)
        #expect(toolbar.autosavesConfiguration == false)
        #expect(toolbar.centeredItemIdentifiers.contains(item.itemIdentifier))
        #expect(item.view === segmented)
        #expect(segmented.segmentCount == 2)
        #expect(segmented.trackingMode == .selectOne)
        #expect(segmented.segmentStyle == .rounded)
        #expect(segmented.label(forSegment: 0) == "Spinloop")
        #expect(segmented.label(forSegment: 1) == "Daemon Connection")
        #expect(segmented.isSelected(forSegment: 0))
        #expect(!segmented.isSelected(forSegment: 1))
        #expect(controller.destinationToolbarGroup?.isSelected(at: 0) == true)
        #expect(!spinloopPane.isHidden)
        #expect(daemonPane.isHidden)
        #expect(window.title == "Spinloop")

        for (pane, title) in [(spinloopPane, "Spinloop"), (daemonPane, "Daemon Connection")] {
            let stack = try #require(pane.subviews.compactMap { $0 as? NSStackView }.first)
            let label = try #require(stack.arrangedSubviews.first as? NSTextField)
            #expect(label.stringValue == title)
        }

        segmented.setSelected(false, forSegment: 0)
        segmented.setSelected(true, forSegment: 1)
        let action = try #require(segmented.action)
        #expect(NSApp.sendAction(action, to: segmented.target, from: segmented))
        window.layoutIfNeeded()
        #expect(spinloopPane.isHidden)
        #expect(!daemonPane.isHidden)
        #expect(!segmented.isSelected(forSegment: 0))
        #expect(segmented.isSelected(forSegment: 1))
        #expect(window.title == "Daemon Connection")

        for fields in [
            [controller.cliPathField, controller.configurationDirectoryField],
            [controller.socketPathField, controller.daemonURLField]
        ] {
            for field in fields {
                let field = try #require(field)
                let row = try #require(field.superview as? NSStackView)
                let label = try #require(row.arrangedSubviews.compactMap {
                    $0 as? NSTextField
                }.first { $0 !== field })
                #expect(abs(label.frame.midY - field.frame.midY) < 1)
                #expect(field.accessibilityLabel() == label.stringValue)
                #expect(field.accessibilityLabelUIElements()?.first as? NSTextField === label)
                #expect(label.accessibilityServesAsTitleForUIElements()?.first as? NSTextField === field)
            }
        }

        window.close()
        controller.show()
        #expect(controller.window === window)
        #expect(!daemonPane.isHidden)
        #expect(segmented.isSelected(forSegment: 1))
        #expect(window.title == "Daemon Connection")
        #expect(controller.saveButton != nil)
        #expect(controller.cancelButton != nil)

        let relaunched = SettingsWindowController(
            defaults: suite,
            environment: [:],
            apply: { _ in },
            openWindow: { _ in }
        )
        relaunched.show()
        #expect(relaunched.window?.title == "Spinloop")
        #expect(relaunched.destinationSegmentedControl?.isSelected(forSegment: 0) == true)
        #expect(relaunched.spinloopPane?.isHidden == false)
        #expect(relaunched.daemonPane?.isHidden == true)
    }

    @Test func testToolbarActionUsesSegmentedSenderAndSynchronizesCompatibilityMirror() throws {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { _ in }
        )
        controller.show()
        let window = try #require(controller.window)
        let segmented = try #require(controller.destinationSegmentedControl)
        let group = try #require(controller.destinationToolbarGroup)

        segmented.selectedSegment = 1
        #expect(group.isSelected(at: 0))
        controller.destinationToolbarItemChanged(segmented)

        #expect(window.title == "Daemon Connection")
        #expect(segmented.isSelected(forSegment: 1))
        #expect(group.isSelected(at: 1))
        #expect(controller.spinloopPane?.isHidden == true)
        #expect(controller.daemonPane?.isHidden == false)

        group.setSelected(true, at: 0)
        group.setSelected(false, at: 1)
        controller.destinationToolbarItemChanged(group)

        #expect(window.title == "Spinloop")
        #expect(segmented.isSelected(forSegment: 0))
        #expect(group.isSelected(at: 0))
        #expect(controller.spinloopPane?.isHidden == false)
        #expect(controller.daemonPane?.isHidden == true)
    }

    @Test func testVisibleSettingsRepresentationPreservesDraftErrorPaneAndFocus() throws {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let window = try #require(controller.window)
        let segmented = try #require(controller.destinationSegmentedControl)
        let daemonURLField = try #require(controller.daemonURLField)
        #expect(window.isVisible)

        controller.cliPathField?.stringValue = "/tmp/unsaved-cli"
        try selectPane(at: 1, controller: controller)
        daemonURLField.stringValue = "http://daemon.example.com:4242"
        #expect(!controller.save())
        let error = try #require(controller.errorMessage)
        #expect(window.makeFirstResponder(daemonURLField))
        let focusedResponder = try #require(window.firstResponder)

        controller.show()
        #expect(controller.window === window)
        #expect(controller.cliPathField?.stringValue == "/tmp/unsaved-cli")
        #expect(controller.errorMessage == error)
        #expect(segmented.isSelected(forSegment: 1))
        #expect(window.title == "Daemon Connection")
        #expect(window.firstResponder === focusedResponder)
    }

    @Test func testClosedSettingsReopeningDiscardsDraftAndClearsError() throws {
        let suite = defaults()
        suite.set("/tmp/persisted-cli", forKey: AppSettings.cliPathKey)
        let controller = SettingsWindowController(
            defaults: suite,
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let window = try #require(controller.window)
        let segmented = try #require(controller.destinationSegmentedControl)
        controller.cliPathField?.stringValue = "/tmp/unsaved-cli"
        try selectPane(at: 1, controller: controller)
        controller.daemonURLField?.stringValue = "http://daemon.example.com:4242"
        #expect(!controller.save())
        #expect(controller.errorMessage != nil)

        window.close()
        #expect(!window.isVisible)
        controller.show()
        #expect(controller.cliPathField?.stringValue == "/tmp/persisted-cli")
        #expect(controller.daemonURLField?.stringValue == "")
        #expect(controller.errorMessage == nil)
        #expect(segmented.isSelected(forSegment: 1))
        #expect(window.title == "Daemon Connection")
    }

    @Test func testApplyFailureDoesNotPersistEditedSettings() throws {
        let suite = defaults()
        suite.set("/tmp/old-cli", forKey: AppSettings.cliPathKey)
        suite.set("/tmp/old-config", forKey: AppSettings.configDirectoryKey)
        suite.set("/tmp/old.sock", forKey: AppSettings.socketPathKey)
        suite.set("https://old.example.com", forKey: AppSettings.daemonURLKey)
        var attempted: DaemonConnectionSettings?
        let controller = SettingsWindowController(
            defaults: suite,
            environment: [:],
            apply: { settings in
                attempted = settings
                throw DaemonClientError.transportFailure
            },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        controller.cliPathField?.stringValue = "/tmp/new-cli"
        controller.configurationDirectoryField?.stringValue = "/tmp/new-config"
        controller.socketPathField?.stringValue = "/tmp/new.sock"
        controller.daemonURLField?.stringValue = "https://new.example.com"

        #expect(!controller.save())
        #expect(attempted?.cliPath == "/tmp/new-cli")
        #expect(attempted?.configurationDirectory == "/tmp/new-config")
        #expect(attempted?.socketPath == "/tmp/new.sock")
        #expect(attempted?.daemonURL == "https://new.example.com")
        #expect(suite.string(forKey: AppSettings.cliPathKey) == "/tmp/old-cli")
        #expect(suite.string(forKey: AppSettings.configDirectoryKey) == "/tmp/old-config")
        #expect(suite.string(forKey: AppSettings.socketPathKey) == "/tmp/old.sock")
        #expect(suite.string(forKey: AppSettings.daemonURLKey) == "https://old.example.com")
        #expect(controller.window?.isVisible == true)
        #expect(controller.errorMessage != nil)
    }

    @Test func testSaveNormalizesAppliedAndPersistedValuesConsistently() throws {
        let suite = defaults()
        var applied: DaemonConnectionSettings?
        let controller = SettingsWindowController(
            defaults: suite,
            environment: [:],
            apply: { applied = $0 },
            openWindow: { _ in }
        )
        controller.show()
        controller.cliPathField?.stringValue = "  /opt/spinloop/bin/spinloop  "
        controller.configurationDirectoryField?.stringValue = "  /tmp/config  "
        controller.socketPathField?.stringValue = "  /tmp/daemon.sock  "
        controller.daemonURLField?.stringValue = "  https://daemon.example.com:4242  "

        #expect(controller.save())
        #expect(applied?.cliPath == "/opt/spinloop/bin/spinloop")
        #expect(applied?.configurationDirectory == "/tmp/config")
        #expect(applied?.socketPath == "/tmp/daemon.sock")
        #expect(applied?.daemonURL == "https://daemon.example.com:4242")
        #expect(suite.string(forKey: AppSettings.cliPathKey) == "/opt/spinloop/bin/spinloop")
        #expect(suite.string(forKey: AppSettings.configDirectoryKey) == "/tmp/config")
        #expect(suite.string(forKey: AppSettings.socketPathKey) == "/tmp/daemon.sock")
        #expect(suite.string(forKey: AppSettings.daemonURLKey) == "https://daemon.example.com:4242")
    }

    @Test func testValidationRevealsAndFocusesFieldsAcrossPanes() throws {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let window = try #require(controller.window)
        let segmented = try #require(controller.destinationSegmentedControl)
        let daemonURLField = try #require(controller.daemonURLField)
        let socketPathField = try #require(controller.socketPathField)
        #expect(window.title == "Spinloop")

        daemonURLField.stringValue = "http://daemon.example.com:4242"
        #expect(!controller.save())
        #expect(window.title == "Daemon Connection")
        #expect(segmented.isSelected(forSegment: 1))
        #expect(controller.spinloopPane?.isHidden == true)
        #expect(controller.daemonPane?.isHidden == false)
        let urlEditor = try #require(daemonURLField.currentEditor())
        #expect(window.firstResponder === urlEditor)

        daemonURLField.stringValue = ""
        socketPathField.stringValue = "@abstract"
        #expect(!controller.save())
        let socketEditor = try #require(socketPathField.currentEditor())
        #expect(window.firstResponder === socketEditor)
        #expect(controller.errorMessage?.contains("socket") == true)
    }

    @Test func testSettingsFocusRestorationAndPaneNavigation() throws {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let window = try #require(controller.window)
        let cliField = try #require(controller.cliPathField)
        let configurationField = try #require(controller.configurationDirectoryField)
        let socketField = try #require(controller.socketPathField)
        let initialEditor = try #require(cliField.currentEditor())
        #expect(window.firstResponder === initialEditor)

        #expect(window.makeFirstResponder(configurationField))
        window.close()
        controller.show()
        let configurationEditor = try #require(configurationField.currentEditor())
        #expect(window.firstResponder === configurationEditor)

        controller.show(destination: .daemonConnection)
        let socketEditor = try #require(socketField.currentEditor())
        #expect(window.firstResponder === socketEditor)
        #expect(window.title == "Daemon Connection")
        let focusedResponder = try #require(window.firstResponder)
        controller.show()
        #expect(window.firstResponder === focusedResponder)

        let order = try #require(window.contentView?.accessibilityChildrenInNavigationOrder())
        #expect(order.count == 2)
        let buttons = try #require(order[1] as? NSStackView)
        let buttonOrder = try #require(buttons.accessibilityChildrenInNavigationOrder())
        #expect(buttonOrder[0] as? NSButton === controller.cancelButton)
        #expect(buttonOrder[1] as? NSButton === controller.saveButton)
    }

    @Test func testEditedClearDaemonURLOverridesEnvironmentAndPersistsExplicitEmpty() throws {
        let suite = defaults()
        let environmentURL = "https://daemon.example.com:4242"
        var applied: DaemonConnectionSettings?
        let controller = SettingsWindowController(
            defaults: suite,
            environment: ["SPINLOOP_DAEMON_URL": environmentURL],
            apply: { applied = $0 },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let field = try #require(controller.daemonURLField)
        #expect(field.placeholderString == environmentURL)

        field.stringValue = "https://other.example.com"
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        field.stringValue = ""
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)

        #expect(controller.save())
        #expect(applied?.daemonURL == "")
        #expect(suite.object(forKey: AppSettings.daemonURLKey) != nil)
        #expect(suite.string(forKey: AppSettings.daemonURLKey) == "")
    }

    @Test func testPaneSwitchMovesFocusAndAccessibilityOrderToVisiblePane() throws {
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) }
        )
        controller.show()
        let window = try #require(controller.window)
        let cliField = try #require(controller.cliPathField)
        let socketField = try #require(controller.socketPathField)
        let spinloopPane = try #require(controller.spinloopPane)
        let daemonPane = try #require(controller.daemonPane)
        #expect(window.firstResponder === cliField.currentEditor())

        try selectPane(at: 1, controller: controller)
        #expect(window.firstResponder === socketField.currentEditor())
        var order = try #require(daemonPane.superview?.accessibilityChildrenInNavigationOrder())
        #expect(order.count == 1)
        #expect(order[0] as? NSView === daemonPane)

        window.close()
        controller.show()
        #expect(window.firstResponder === socketField.currentEditor())
        order = try #require(daemonPane.superview?.accessibilityChildrenInNavigationOrder())
        #expect(order.count == 1)
        #expect(order[0] as? NSView === daemonPane)

        try selectPane(at: 0, controller: controller)
        #expect(window.firstResponder === cliField.currentEditor())
        order = try #require(spinloopPane.superview?.accessibilityChildrenInNavigationOrder())
        #expect(order.count == 1)
        #expect(order[0] as? NSView === spinloopPane)
    }

    @Test func testSettingsAnnouncesPaneAndValidationChanges() throws {
        var announcements: [String] = []
        let controller = SettingsWindowController(
            defaults: defaults(),
            environment: [:],
            apply: { _ in },
            openWindow: { $0.makeKeyAndOrderFront(nil) },
            announce: { announcements.append($0) }
        )
        controller.show()
        #expect(announcements.isEmpty)

        controller.daemonURLField?.stringValue = "http://daemon.example.com:4242"
        #expect(!controller.save())
        let error = try #require(controller.errorMessage)
        #expect(announcements.count == 2)
        #expect(announcements[0] == "Daemon Connection settings")
        #expect(announcements[1] == error)
        #expect(controller.errorField?.accessibilityIdentifier() == "settings-error")
        #expect(controller.errorField?.stringValue == error)

        try selectPane(at: 0, controller: controller)
        #expect(announcements.count == 3)
        #expect(announcements[2] == "Spinloop settings")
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

    private func selectPane(at index: Int, controller: SettingsWindowController) throws {
        let segmented = try #require(controller.destinationSegmentedControl)
        segmented.setSelected(index == 0, forSegment: 0)
        segmented.setSelected(index == 1, forSegment: 1)
        let action = try #require(segmented.action)
        #expect(NSApp.sendAction(action, to: segmented.target, from: segmented))
    }
}
