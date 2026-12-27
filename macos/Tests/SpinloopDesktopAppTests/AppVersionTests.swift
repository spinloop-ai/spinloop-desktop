import Foundation
import Testing
@testable import SpinloopDesktopApp

@Suite
struct AppVersionTests {
    @Test func testCurrentPreservesBundleVersion() {
        #expect(AppVersion.current(version: " 1.2.3 ") == "1.2.3")
    }

    @Test func testCurrentUsesDevForMissingOrBlankMetadata() {
        #expect(AppVersion.current(version: nil) == "dev")
        #expect(AppVersion.current(version: " ") == "dev")
    }

    @Test func testCurrentReadsBundleMetadata() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let contents = directory.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let plist: [String: Any] = ["CFBundleShortVersionString": "9.8.7"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        let bundle = try #require(Bundle(path: directory.path))

        #expect(AppVersion.current(bundle: bundle) == "9.8.7")
    }
}
