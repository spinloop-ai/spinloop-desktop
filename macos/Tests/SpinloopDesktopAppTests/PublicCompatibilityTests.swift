import AppKit
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private typealias OriginalMenuControllerInit = @MainActor (
    (any DaemonClient)?,
    (any AliasStarter)?,
    UserDefaults,
    [String: String],
    UInt64,
    (any HTTPTransport)?,
    LogWindowController?,
    ResolvedDaemonConnection?,
    (any DaemonProcessControlling)?,
    SettingsWindowController?,
    ((NSWindow) -> Void)?,
    AboutWindowController?,
    WindowPresentation?
) -> MenuBarController

private typealias OriginalSettingsInit = @MainActor (
    UserDefaults,
    [String: String],
    @escaping (DaemonConnectionSettings) throws -> Void,
    ((NSWindow) -> Void)?,
    WindowPresentation?,
    (([String: String]) -> String?)?
) -> SettingsWindowController

private typealias OriginalLogInit = @MainActor (
    any DaemonClient,
    ((NSWindow) -> Void)?,
    WindowPresentation?
) -> LogWindowController

private typealias OriginalAboutInit = @MainActor (
    any DaemonClient,
    @escaping () -> String,
    ((NSWindow) -> Void)?,
    WindowPresentation?,
    @escaping (URL) -> Void
) -> AboutWindowController

@MainActor
struct PublicCompatibilityTests {
    @Test func testOriginalPublicFunctionReferencesRemainValid() {
        let menuInit: OriginalMenuControllerInit = MenuBarController.init
        let settingsInit: OriginalSettingsInit = SettingsWindowController.init
        let logInit: OriginalLogInit = LogWindowController.init
        let aboutInit: OriginalAboutInit = AboutWindowController.init
        let show: @MainActor (SettingsWindowController) -> Void = { $0.show() }
        let update: @MainActor (AboutWindowController, any DaemonClient) -> Void = { $0.updateClient($1) }

        _ = menuInit
        _ = settingsInit
        _ = logInit
        _ = aboutInit
        _ = show
        _ = update
        #expect(Bool(true), "Original public function references compile")
    }
}
