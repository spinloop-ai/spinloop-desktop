import Foundation
import XCTest
@testable import SpinloopDesktopCore

final class DiscoveryTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinloopDesktopTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
    }

    func testConfigurationPrecedenceAndHomeFallback() throws {
        XCTAssertEqual(
            try ConfigurationDiscovery.directory(explicit: "/explicit", environment: ["SPINLOOP_CONFIG_DIR": "/environment"], home: "/home/test"),
            "/explicit"
        )
        XCTAssertEqual(
            try ConfigurationDiscovery.directory(environment: ["SPINLOOP_CONFIG_DIR": "/environment", "XDG_CONFIG_HOME": "/xdg"], home: "/home/test"),
            "/environment"
        )
        XCTAssertEqual(
            try ConfigurationDiscovery.directory(environment: ["XDG_CONFIG_HOME": "/xdg"], home: "/home/test"),
            "/xdg/spinloop"
        )
        XCTAssertEqual(
            try ConfigurationDiscovery.directory(environment: [:], home: "/home/test"),
            "/home/test/.config/spinloop"
        )
    }

    func testAliasesAreReadOnlySortedAndMissingFileIsEmpty() throws {
        let directory = temporaryDirectory.appendingPathComponent("config")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let config = directory.appendingPathComponent("config.json")
        try Data(#"{"harness":"opencode","aliases":{"zeta":"/tmp/Z","alpha":"/tmp/A"}}"#.utf8).write(to: config)
        let aliases = try AliasStore.load(directory: directory.path)
        XCTAssertEqual(aliases.map(\.name), ["alpha", "zeta"])
        XCTAssertEqual(aliases.map(\.reference), ["/tmp/A", "/tmp/Z"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: config.path))
        XCTAssertEqual(try AliasStore.load(directory: temporaryDirectory.appendingPathComponent("missing").path), [])
    }

    func testMalformedAliasesAreActionable() throws {
        let directory = temporaryDirectory.appendingPathComponent("bad")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"aliases":{"bad":42}}"#.utf8).write(to: directory.appendingPathComponent("config.json"))
        XCTAssertThrowsError(try AliasStore.load(directory: directory.path)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Cannot read Spinloop configuration"))
        }
    }

    func testExplicitCLWorksWithEmptyPath() throws {
        let cli = temporaryDirectory.appendingPathComponent("spinloop-test")
        XCTAssertTrue(FileManager.default.createFile(atPath: cli.path, contents: Data("#!/bin/sh\nexit 0\n".utf8)))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let resolved = try CLIDiscovery.resolve(explicit: cli.path, environment: ["PATH": ""], home: "/none")
        XCTAssertEqual(resolved.path, cli.path)
    }

    func testProcessExecutorUsesExplicitCLIAndConfigWithoutShell() throws {
        let cli = temporaryDirectory.appendingPathComponent("spinloop-fake")
        let script = "#!/bin/sh\nprintf 'args=%s config=%s path=%s' \"$*\" \"$SPINLOOP_CONFIG_DIR\" \"$PATH\"\n"
        XCTAssertTrue(FileManager.default.createFile(atPath: cli.path, contents: Data(script.utf8)))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let result = try ProcessCLIExecutor().execute(
            executable: cli,
            arguments: ["serve", "registered-alias", "--api"],
            environment: ["PATH": "", "SPINLOOP_CONFIG_DIR": "/launchd/config"]
        )
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.standardOutput.contains("args=serve registered-alias --api"))
        XCTAssertTrue(result.standardOutput.contains("config=/launchd/config"))
    }

    func testMissingCLHasActionableError() {
        XCTAssertThrowsError(try CLIDiscovery.resolve(explicit: nil, environment: ["PATH": ""], home: "/none")) { error in
            XCTAssertTrue(error.localizedDescription.contains("SPINLOOP_CLI_PATH"))
        }
    }
}
