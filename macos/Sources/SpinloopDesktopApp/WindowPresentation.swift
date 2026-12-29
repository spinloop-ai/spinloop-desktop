import AppKit

/// Presents a native window after activating the menu-bar application.
/// Closures are injectable so focus ordering can be tested without a window server.
@MainActor
public struct WindowPresentation {
    private let activate: (() -> Void)?
    private let center: ((NSWindow) -> Void)?
    private let orderFront: ((NSWindow) -> Void)?

    public init(
        activate: (() -> Void)? = nil,
        orderFront: ((NSWindow) -> Void)? = nil,
        center: ((NSWindow) -> Void)? = nil
    ) {
        self.activate = activate
        self.orderFront = orderFront
        self.center = center
    }

    public func present(_ window: NSWindow) {
        if let activate {
            activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        if let center {
            center(window)
        } else {
            window.center()
        }
        if let orderFront {
            orderFront(window)
        } else {
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
        }
    }
}
