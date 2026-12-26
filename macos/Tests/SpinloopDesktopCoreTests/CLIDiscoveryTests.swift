import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
struct CLIDiscoveryTests {
    private func executable(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @Test func testDiscoveryUsesKnownHomePathBeforePathFallback() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let known = root.appendingPathComponent(".local/bin/spinloop")
        let fallback = root.appendingPathComponent("path/spinloop")
        try executable(at: known)
        try executable(at: fallback)

        #expect(CLIDiscovery.discover(environment: ["PATH": fallback.deletingLastPathComponent().path], home: root.path, knownLocations: [known.path]) == known.path)

        try FileManager.default.removeItem(at: known)
        #expect(CLIDiscovery.discover(environment: ["PATH": fallback.deletingLastPathComponent().path], home: root.path, knownLocations: [known.path]) == fallback.path)
    }

    @Test func testResolveValidatesExplicitCLIAndRejectsMissingExecutable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cli = root.appendingPathComponent("spinloop")
        try executable(at: cli)

        #expect(try CLIDiscovery.resolve(configured: cli.path, environment: [:]) == cli.path)
        #expect(throws: DaemonProcessError.self, performing: {
            _ = try CLIDiscovery.resolve(configured: root.appendingPathComponent("missing").path, environment: [:])
        })
    }
}
