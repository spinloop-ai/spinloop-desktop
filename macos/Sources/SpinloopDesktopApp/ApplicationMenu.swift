import AppKit

@MainActor
enum ApplicationMenu {
    static func make(controller: MenuBarController) -> NSMenu {
        let menu = NSMenu(title: "Main")
        menu.addItem(submenu(
            title: "Spinloop Desktop",
            items: [
                item(
                    title: "About Spinloop Desktop",
                    action: #selector(MenuBarController.showAboutItem),
                    target: controller
                ),
                .separator(),
                item(
                    title: "Settings…",
                    action: #selector(MenuBarController.showSettings),
                    keyEquivalent: ",",
                    target: controller
                ),
                .separator(),
                item(
                    title: "Quit Spinloop Desktop",
                    action: #selector(MenuBarController.quit),
                    keyEquivalent: "q",
                    target: controller
                )
            ]
        ))
        menu.addItem(submenu(
            title: "Edit",
            items: [
                item(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z"),
                item(title: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z"),
                .separator(),
                item(title: "Cut", action: NSSelectorFromString("cut:"), keyEquivalent: "x"),
                item(title: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c"),
                item(title: "Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v"),
                item(title: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
            ]
        ))
        menu.addItem(submenu(
            title: "View",
            items: [
                item(
                    title: "Spinloop Settings…",
                    action: #selector(MenuBarController.showSpinloopSettings),
                    target: controller
                ),
                item(
                    title: "Daemon Connection Settings…",
                    action: #selector(MenuBarController.showDaemonConnectionSettings),
                    target: controller
                )
            ]
        ))
        menu.addItem(submenu(
            title: "Window",
            items: [
                item(
                    title: "Close",
                    action: NSSelectorFromString("performClose:"),
                    keyEquivalent: "w"
                ),
                item(
                    title: "Bring All to Front",
                    action: NSSelectorFromString("arrangeInFront:"),
                    target: NSApplication.shared
                )
            ]
        ))
        menu.delegate = controller.menuOpenState
        for item in menu.items {
            item.submenu?.delegate = controller.menuOpenState
        }
        return menu
    }

    private static func item(
        title: String,
        action: Selector?,
        keyEquivalent: String = "",
        target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        return item
    }

    private static func submenu(title: String, items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        for child in items {
            menu.addItem(child)
        }
        item.submenu = menu
        return item
    }
}
