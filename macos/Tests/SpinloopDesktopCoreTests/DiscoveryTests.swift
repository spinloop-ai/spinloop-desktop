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

    @Test func testAliasesAreReadOnlySortedAndMissingFileIsEmpty() throws {
        let directory = temporaryDirectory.appendingPathComponent("config")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let config = directory.appendingPathComponent("config.json")
        try Data(#"{"harness":"opencode","aliases":{"zeta":"/tmp/Z","alpha":"/tmp/A"}}"#.utf8).write(to: config)
        let aliases = try AliasStore.load(directory: directory.path)
        #expect(aliases.map(\.name) == ["alpha", "zeta"])
        #expect(aliases.map(\.reference) == ["/tmp/A", "/tmp/Z"])
        #expect(FileManager.default.fileExists(atPath: config.path))
        #expect(try AliasStore.load(directory: temporaryDirectory.appendingPathComponent("missing").path) == [])
    }

    @Test func testMalformedAliasesAreActionable() throws {
        let directory = temporaryDirectory.appendingPathComponent("bad")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"aliases":{"bad":42}}"#.utf8).write(to: directory.appendingPathComponent("config.json"))
        let error = #expect(throws: DiscoveryError.self, performing: { try AliasStore.load(directory: directory.path) })
        #expect(error?.localizedDescription.contains("Cannot read Spinloop configuration") == true)
    }
}
