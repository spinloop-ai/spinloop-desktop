import AppKit

@MainActor
final class MenuOpenState: NSObject, NSMenuDelegate {
    private var openMenus: Set<ObjectIdentifier> = []

    var isOpen: Bool {
        !openMenus.isEmpty
    }

    var onMenuClosed: (() -> Void)?

    func open(_ menu: NSMenu) {
        openMenus.insert(ObjectIdentifier(menu))
    }

    func close(_ menu: NSMenu) {
        openMenus.remove(ObjectIdentifier(menu))
        if openMenus.isEmpty {
            onMenuClosed?()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        open(menu)
    }

    func menuDidClose(_ menu: NSMenu) {
        close(menu)
    }
}
