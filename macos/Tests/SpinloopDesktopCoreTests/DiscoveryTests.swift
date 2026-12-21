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

    func testProcessExecutorUsesExplicitCLIAndConfigWithoutShell() async throws {
        let cli = temporaryDirectory.appendingPathComponent("spinloop-fake")
        let script = "#!/bin/sh\nprintf 'args=%s config=%s path=%s' \"$*\" \"$SPINLOOP_CONFIG_DIR\" \"$PATH\"\n"
        XCTAssertTrue(FileManager.default.createFile(atPath: cli.path, contents: Data(script.utf8)))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let result = try await ProcessCLIExecutor().execute(
            executable: cli,
            arguments: ["serve", "registered-alias", "--api"],
            environment: ["PATH": "", "SPINLOOP_CONFIG_DIR": "/launchd/config"]
        )
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.standardOutput.contains("args=serve registered-alias --api"))
        XCTAssertTrue(result.standardOutput.contains("config=/launchd/config"))
    }

    func testProcessExecutorWithholdsCredentialOutputOnFailure() async throws {
        let cli = temporaryDirectory.appendingPathComponent("spinloop-credential-failure")
        let script = "#!/bin/sh\nprintf '%s\\n' '--api-key discovery-secret-placeholder' >&2\nexit 7\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        do {
            _ = try await ProcessCLIExecutor().execute(
                executable: cli,
                arguments: ["serve", "registered", "--dry-run"],
                environment: ["PATH": "/bin:/usr/bin"]
            )
            XCTFail("credential-bearing process failure was reported as success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("withheld"))
            XCTAssertFalse(error.localizedDescription.contains("discovery-secret-placeholder"))
        }
    }

    func testMissingCLHasActionableError() {
        XCTAssertThrowsError(try CLIDiscovery.resolve(explicit: nil, environment: ["PATH": ""], home: "/none")) { error in
            XCTAssertTrue(error.localizedDescription.contains("SPINLOOP_CLI_PATH"))
        }
    }

    func testPATHFallbackAppendsSpinloopExecutableName() throws {
        let bin = temporaryDirectory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let executable = bin.appendingPathComponent("spinloop")
        XCTAssertTrue(FileManager.default.createFile(atPath: executable.path, contents: Data("#!/bin/sh\nexit 0\n".utf8)))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let resolved = try CLIDiscovery.resolve(environment: ["PATH": bin.path], home: "/none", knownLocations: [])
        XCTAssertEqual(resolved.path, executable.path)
    }

    func testPATHRejectsDirectoriesAndNonExecutableFiles() throws {
        let bin = temporaryDirectory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let directory = bin.appendingPathComponent("spinloop")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertThrowsError(try CLIDiscovery.resolve(environment: ["PATH": bin.path], home: "/none", knownLocations: [])) { error in
            XCTAssertEqual(error as? DiscoveryError, .cliNotFound)
        }
        try FileManager.default.removeItem(at: directory)
        XCTAssertTrue(FileManager.default.createFile(atPath: directory.path, contents: Data("not executable".utf8)))
        XCTAssertThrowsError(try CLIDiscovery.resolve(environment: ["PATH": bin.path], home: "/none", knownLocations: [])) { error in
            XCTAssertEqual(error as? DiscoveryError, .cliNotFound)
        }
    }

    func testExplicitDirectoryIsNotAcceptedAsCLI() throws {
        XCTAssertThrowsError(try CLIDiscovery.resolve(explicit: temporaryDirectory.path, environment: ["PATH": ""], home: "/none")) { error in
            XCTAssertEqual(error as? DiscoveryError, .cliNotExecutable(temporaryDirectory.path))
        }
    }

    func testExecutableSymlinkIsAcceptedButDirectorySymlinkIsRejected() throws {
        let executable = temporaryDirectory.appendingPathComponent("spinloop-target")
        XCTAssertTrue(FileManager.default.createFile(atPath: executable.path, contents: Data("#!/bin/sh\nexit 0\n".utf8)))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let link = temporaryDirectory.appendingPathComponent("spinloop-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: executable)
        XCTAssertEqual(try CLIDiscovery.resolve(explicit: link.path, environment: [:], home: "/none").path, link.path)

        let directoryLink = temporaryDirectory.appendingPathComponent("spinloop-directory-link")
        try FileManager.default.createSymbolicLink(at: directoryLink, withDestinationURL: temporaryDirectory)
        XCTAssertThrowsError(try CLIDiscovery.resolve(explicit: directoryLink.path, environment: [:], home: "/none")) { error in
            XCTAssertEqual(error as? DiscoveryError, .cliNotExecutable(directoryLink.path))
        }
    }

    func testProcessExecutorDrainsLargeStdoutAndStderr() async throws {
        let cli = temporaryDirectory.appendingPathComponent("spinloop-loud")
        let script = "#!/bin/sh\n/bin/dd if=/dev/zero bs=1048576 count=1 2>/dev/null\n/bin/dd if=/dev/zero bs=1048576 count=1 1>&2 2>/dev/null\n"
        XCTAssertTrue(FileManager.default.createFile(atPath: cli.path, contents: Data(script.utf8)))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let result = try await ProcessCLIExecutor().execute(
            executable: cli,
            arguments: [],
            environment: ["PATH": "/bin:/usr/bin"]
        )
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.standardOutput.utf8.count, 1_048_576)
        XCTAssertEqual(result.standardError.utf8.count, 1_048_576)
    }
}
