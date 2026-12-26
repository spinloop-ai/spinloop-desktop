import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
final class DiscoveryTests {
    private let temporaryDirectory: URL

    init() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinloopDesktopTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    @Test func testConfigurationPrecedenceAndHomeFallback() throws {
        #expect(
            try ConfigurationDiscovery.directory(explicit: "/explicit", environment: ["SPINLOOP_CONFIG_DIR": "/environment"], home: "/home/test") == "/explicit"
        )
        #expect(
            try ConfigurationDiscovery.directory(environment: ["SPINLOOP_CONFIG_DIR": "/environment", "XDG_CONFIG_HOME": "/xdg"], home: "/home/test") == "/environment"
        )
        #expect(
            try ConfigurationDiscovery.directory(environment: ["XDG_CONFIG_HOME": "/xdg"], home: "/home/test") == "/xdg/spinloop"
        )
        #expect(
            try ConfigurationDiscovery.directory(environment: [:], home: "/home/test") == "/home/test/.config/spinloop"
        )
    }

}
