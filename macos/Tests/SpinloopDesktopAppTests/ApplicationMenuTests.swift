import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private final class EditingActionRecorder: NSResponder {
    override var acceptsFirstResponder: Bool { true }
    private(set) var actions: [String] = []

    @objc func selectAll(_ sender: Any) { actions.append("Select All") }
    @objc func cut(_ sender: Any) { actions.append("Cut") }
    @objc func copy(_ sender: Any) { actions.append("Copy") }
    @objc func paste(_ sender: Any) { actions.append("Paste") }
    @objc func undo(_ sender: Any) { actions.append("Undo") }
    @objc func redo(_ sender: Any) { actions.append("Redo") }
}

@Suite(.serialized)
@MainActor
struct ApplicationMenuTests {
    @Test func testApplicationMenuStructureAndPaneActionRouting() throws {
        let application = NSApplication.shared
        let previousMenu = application.mainMenu
        defer { application.mainMenu = previousMenu }
        var openedWindows: [NSWindow] = []
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "ApplicationMenuTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            settingsWindowOpener: { openedWindows.append($0) }
        )
        let delegate = AppDelegate(controller: controller)
        delegate.installApplicationMenu()

        let menu = try #require(application.mainMenu)
        #expect(menu.items.map(\.title) == ["Spinloop Desktop", "Edit", "View", "Window"])
        #expect(controller.menu !== menu)
        let items = flatten(menu)
        let settings = try #require(items.first { $0.title == "Settings…" })
        #expect(settings.keyEquivalent == ",")
        #expect(settings.target === controller)
        #expect(items.contains { $0.title == "About Spinloop Desktop" })
        let quit = try #require(items.first { $0.title == "Quit Spinloop Desktop" })
        #expect(quit.keyEquivalent == "q")
        #expect(quit.target === controller)
        #expect(quit.action == #selector(MenuBarController.quit))
        #expect(items.contains { $0.title == "Close" && $0.keyEquivalent == "w" })
        #expect(items.contains { $0.title == "Bring All to Front" })
        for (title, key) in [("Undo", "z"), ("Redo", "Z"), ("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
            #expect(items.contains { $0.title == title && $0.keyEquivalent == key })
        }

        let daemonItem = try #require(items.first { $0.title == "Daemon Connection Settings…" })
        #expect(daemonItem.target === controller)
        let action = try #require(daemonItem.action)
        #expect(application.sendAction(action, to: daemonItem.target, from: daemonItem))
        #expect(openedWindows.count == 1)
        let settingsController = try #require(controller.settingsWindowController)
        #expect(settingsController.window === openedWindows[0])
        #expect(settingsController.window?.title == "Daemon Connection")
        #expect(settingsController.destinationSegmentedControl?.isSelected(forSegment: 1) == true)
    }

    @Test func testSettingsAndPaneMenuActionsPresentOncePerInvocation() throws {
        let application = NSApplication.shared
        let previousMenu = application.mainMenu
        defer { application.mainMenu = previousMenu }
        var openedWindows: [NSWindow] = []
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "ApplicationMenuTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            settingsWindowOpener: {
                openedWindows.append($0)
                $0.makeKeyAndOrderFront(nil)
            }
        )
        AppDelegate(controller: controller).installApplicationMenu()
        let items = flatten(try #require(application.mainMenu))
        let settingsItem = try #require(items.first { $0.title == "Settings…" })
        let spinloopItem = try #require(items.first { $0.title == "Spinloop Settings…" })
        let daemonItem = try #require(items.first { $0.title == "Daemon Connection Settings…" })

        for item in [settingsItem, settingsItem, spinloopItem, daemonItem] {
            let action = try #require(item.action)
            #expect(application.sendAction(action, to: item.target, from: item))
        }
        #expect(openedWindows.count == 4)
        #expect(openedWindows.allSatisfy { $0 === openedWindows[0] })
        let settings = try #require(controller.settingsWindowController)
        #expect(settings.window === openedWindows[0])
        #expect(settings.window?.title == "Daemon Connection")
        #expect(settings.destinationSegmentedControl?.isSelected(forSegment: 1) == true)
    }

    @Test func testCommandCommaAndCloseKeyPathsReuseOneWindow() throws {
        let application = NSApplication.shared
        let previousMenu = application.mainMenu
        defer { application.mainMenu = previousMenu }
        var openedWindows: [NSWindow] = []
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "ApplicationMenuTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            settingsWindowOpener: {
                openedWindows.append($0)
                $0.makeKeyAndOrderFront(nil)
            }
        )
        AppDelegate(controller: controller).installApplicationMenu()
        let items = flatten(try #require(application.mainMenu))
        let settingsItem = try #require(items.first { $0.title == "Settings…" })
        let settingsAction = try #require(settingsItem.action)
        #expect(application.sendAction(settingsAction, to: settingsItem.target, from: settingsItem))
        let window = try #require(openedWindows.first)
        #expect(window.isVisible)

        application.sendEvent(commandEvent(character: ",", keyCode: 43, window: window))
        #expect(openedWindows.count == 2)
        #expect(openedWindows[1] === window)
        #expect(window.isVisible)

        let menu = try #require(application.mainMenu)
        let closeItem = try #require(flatten(menu).first { $0.title == "Close" })
        // Explicit target avoids the headless harness's TUINSWindow key-window ownership.
        closeItem.target = window
        let closeEvent = commandEvent(character: "w", keyCode: 13, window: window)
        #expect(application.mainMenu?.performKeyEquivalent(with: closeEvent) == true)
        #expect(!window.isVisible)
        application.sendEvent(commandEvent(character: ",", keyCode: 43, window: window))
        #expect(openedWindows.count == 3)
        #expect(openedWindows[2] === window)
        #expect(window.isVisible)
    }

    @Test func testCloseAndBringAllMenuActions() throws {
        let application = NSApplication.shared
        let previousMenu = application.mainMenu
        defer { application.mainMenu = previousMenu }
        var openedWindows: [NSWindow] = []
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "ApplicationMenuTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            settingsWindowOpener: {
                openedWindows.append($0)
                $0.makeKeyAndOrderFront(nil)
            }
        )
        AppDelegate(controller: controller).installApplicationMenu()
        let items = flatten(try #require(application.mainMenu))
        let settingsItem = try #require(items.first { $0.title == "Settings…" })
        let settingsAction = try #require(settingsItem.action)
        #expect(application.sendAction(settingsAction, to: settingsItem.target, from: settingsItem))
        let window = try #require(openedWindows.first)
        let closeItem = try #require(items.first { $0.title == "Close" })
        let closeAction = try #require(closeItem.action)
        // Explicit target avoids the headless harness's TUINSWindow key-window ownership.
        closeItem.target = window
        #expect(application.sendAction(closeAction, to: closeItem.target, from: closeItem))
        #expect(!window.isVisible)

        #expect(application.sendAction(settingsAction, to: settingsItem.target, from: settingsItem))
        #expect(openedWindows.count == 2)
        #expect(openedWindows[1] === window)
        window.orderBack(nil)
        let bringItem = try #require(items.first { $0.title == "Bring All to Front" })
        let bringAction = try #require(bringItem.action)
        #expect(application.sendAction(bringAction, to: bringItem.target, from: bringItem))
        #expect(window.isVisible)
    }

    @Test func testEditingMenuCommandsRouteOnceWithoutSystemPasteboard() throws {
        let application = NSApplication.shared
        let previousMenu = application.mainMenu
        defer { application.mainMenu = previousMenu }
        var openedWindows: [NSWindow] = []
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "ApplicationMenuTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            settingsWindowOpener: {
                openedWindows.append($0)
                $0.makeKeyAndOrderFront(nil)
            }
        )
        AppDelegate(controller: controller).installApplicationMenu()
        let items = flatten(try #require(application.mainMenu))
        let settingsItem = try #require(items.first { $0.title == "Settings…" })
        let settingsAction = try #require(settingsItem.action)
        #expect(application.sendAction(settingsAction, to: settingsItem.target, from: settingsItem))
        let window = try #require(openedWindows.first)
        #expect(window.responds(to: NSSelectorFromString("undo:")))
        #expect(window.responds(to: NSSelectorFromString("redo:")))

        let recorder = EditingActionRecorder()
        #expect(window.makeFirstResponder(recorder))
        #expect(window.firstResponder === recorder)
        for title in ["Select All", "Cut", "Copy", "Paste", "Undo", "Redo"] {
            let item = try #require(items.first { $0.title == title })
            #expect(item.target == nil)
            // TUINSWindow retains key status in this headless harness, so nil-target
            // routing requires the running-app manual check. Use an isolated target here.
            item.target = recorder
            let action = try #require(item.action)
            #expect(application.sendAction(action, to: recorder, from: item))
        }
        #expect(recorder.actions == ["Select All", "Cut", "Copy", "Paste", "Undo", "Redo"])
    }

    @Test func testMainMenuHierarchyDefersAnnouncementUntilAllMenusClose() async throws {
        let application = NSApplication.shared
        let previousMenu = application.mainMenu
        defer { application.mainMenu = previousMenu }
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        let controller = MenuBarController(
            client: client,
            defaults: UserDefaults(suiteName: "ApplicationMenuTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { announcements.append($0); return true }
        )
        AppDelegate(controller: controller).installApplicationMenu()
        await controller.refresh().value
        #expect(announcements.count == 1)

        let menu = try #require(application.mainMenu)
        let appMenu = try #require(menu.items[0].submenu)
        let viewMenu = try #require(menu.items[2].submenu)
        let appMenuDelegate = try #require(appMenu.delegate)
        #expect(viewMenu.delegate === controller.menuOpenState)
        appMenuDelegate.menuWillOpen?(appMenu)
        controller.menuOpenState.open(viewMenu)

        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 75))
        await controller.refresh().value
        #expect(announcements.count == 1)

        appMenuDelegate.menuDidClose?(appMenu)
        await drainMainQueue()
        #expect(announcements.count == 1)

        controller.menuOpenState.close(viewMenu)
        await drainMainQueue()
        #expect(announcements.count == 2)
        #expect(announcements.last?.contains("Engine metrics updated.") == true)
    }

    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    private func commandEvent(character: String, keyCode: UInt16, window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: character,
            charactersIgnoringModifiers: character,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func flatten(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in
            var result = [item]
            if let submenu = item.submenu {
                result.append(contentsOf: flatten(submenu))
            }
            return result
        }
    }
}
