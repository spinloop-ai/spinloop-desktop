import AppKit
import SpinloopDesktopApp

@main
struct SpinloopDesktopMain {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        // NSApplication's delegate is not a owning reference on every macOS
        // release; keep it alive for the lifetime of the menu-bar process.
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
