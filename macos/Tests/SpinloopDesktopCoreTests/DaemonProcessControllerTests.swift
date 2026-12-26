import Foundation
import Testing
@testable import SpinloopDesktopCore

private final class FakeDaemonProcess: DaemonProcess, @unchecked Sendable {
    private var identifierValue: Int32 = 4242
    private let lock = NSLock()
    private let waitSemaphore = DispatchSemaphore(value: 0)
    private var running = true
    var ignoresTermination = false
    private var terminateCountValue = 0
    private var killCountValue = 0

    var processIdentifier: Int32 {
        lock.lock()
        defer { lock.unlock() }
        return identifierValue
    }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    var terminateCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return terminateCountValue
    }

    var killCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return killCountValue
    }

    func waitUntilExit() -> Int32 {
        lock.lock()
        if !running {
            lock.unlock()
            return 0
        }
        lock.unlock()
        waitSemaphore.wait()
        lock.lock()
        running = false
        lock.unlock()
        return 0
    }

    func terminate() {
        lock.lock()
        terminateCountValue += 1
        if !ignoresTermination { running = false }
        let shouldSignal = !ignoresTermination
        lock.unlock()
        if shouldSignal { waitSemaphore.signal() }
    }

    func kill() {
        lock.lock()
        killCountValue += 1
        running = false
        lock.unlock()
        waitSemaphore.signal()
    }

    func finish() {
        lock.lock()
        running = false
        lock.unlock()
        waitSemaphore.signal()
    }

    func changeIdentifier(_ value: Int32) {
        lock.lock()
        identifierValue = value
        lock.unlock()
    }
}

private final class FakeDaemonProcessLauncher: DaemonProcessLaunching, @unchecked Sendable {
    let process: FakeDaemonProcess
    private var launchesValue: [(URL, [String], [String: String])] = []

    init(process: FakeDaemonProcess) {
        self.process = process
    }

    var launches: [(URL, [String], [String: String])] { launchesValue }

    func launch(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]
    ) throws -> any DaemonProcess {
        launchesValue.append((executableURL, arguments, environment))
        return process
    }
}

@Suite(.serialized)
@MainActor
struct DaemonProcessControllerTests {
    private func connection(socketPath: String, cliPath: String = "/bin/echo") -> ResolvedDaemonConnection {
        ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-config",
            cliPath: cliPath,
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
    }

    private func temporarySocketPath() throws -> (URL, String) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return (directory, directory.appendingPathComponent("daemon.sock").path)
    }

    private func startController(
        process: FakeDaemonProcess,
        socketPath: String
    ) async throws -> (DaemonProcessController, FakeDaemonProcessLauncher) {
        let launcher = FakeDaemonProcessLauncher(process: process)
        let controller = DaemonProcessController(
            launcher: launcher,
            readinessProbe: { _ in true },
            readinessTimeout: 0.2,
            readinessIntervalNanoseconds: 1_000_000,
            terminationTimeout: 0.03,
            terminationPollIntervalNanoseconds: 1_000_000
        )
        try await controller.start(connection: connection(socketPath: socketPath))
        return (controller, launcher)
    }

    @Test func testStartLaunchesDirectDaemonWithUDSAndConfiguration() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        defer { process.finish() }
        let launcher = FakeDaemonProcessLauncher(process: process)
        let controller = DaemonProcessController(
            launcher: launcher,
            readinessProbe: { _ in true },
            readinessTimeout: 0.2,
            readinessIntervalNanoseconds: 1_000_000
        )

        try await controller.start(
            connection: connection(socketPath: socketPath),
            environment: ["PATH": "/bin", "SPINLOOP_API_TOKEN": "secret"]
        )

        #expect(controller.state == .running)
        #expect(controller.processIdentifier == process.processIdentifier)
        #expect(launcher.launches.count == 1)
        let launch = try #require(launcher.launches.first)
        #expect(launch.0 == URL(fileURLWithPath: "/bin/echo"))
        #expect(launch.1 == ["daemon", "--api-socket", socketPath])
        #expect(launch.2["SPINLOOP_CONFIG_DIR"] == "/tmp/spinloop-config")
        #expect(launch.1.contains("secret") == false)
        process.finish()
        for _ in 0..<20 {
            if controller.state == .idle { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        #expect(controller.state == .idle)
    }

    @Test func testExistingSocketIsNotAdoptedOrRemoved() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(FileManager.default.createFile(atPath: socketPath, contents: Data("existing".utf8)))
        let process = FakeDaemonProcess()
        let launcher = FakeDaemonProcessLauncher(process: process)
        let controller = DaemonProcessController(launcher: launcher, readinessProbe: { _ in true })

        do {
            try await controller.start(connection: connection(socketPath: socketPath))
            #expect(Bool(false), "Expected existing socket refusal")
        } catch {
            #expect(error as? DaemonProcessError == .socketAlreadyExists)
        }
        #expect(launcher.launches.isEmpty)
        #expect(FileManager.default.fileExists(atPath: socketPath))
        process.finish()
    }

    @Test func testStartupFailureCleansUpOnlyLaunchedChild() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        defer { process.finish() }
        let launcher = FakeDaemonProcessLauncher(process: process)
        let controller = DaemonProcessController(
            launcher: launcher,
            readinessProbe: { _ in false },
            readinessTimeout: 0.03,
            readinessIntervalNanoseconds: 1_000_000
        )

        do {
            try await controller.start(connection: connection(socketPath: socketPath))
            #expect(Bool(false), "Expected startup failure")
        } catch {
            #expect(error as? DaemonProcessError == .startupFailed)
        }
        #expect(process.terminateCount == 1)
        #expect(process.killCount == 0)
        #expect(controller.state == .idle)
        #expect(controller.processIdentifier == nil)
    }

    @Test func testMissingCLIFailsBeforeLaunch() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        defer { process.finish() }
        let launcher = FakeDaemonProcessLauncher(process: process)
        let controller = DaemonProcessController(launcher: launcher, readinessProbe: { _ in true })

        do {
            try await controller.start(connection: connection(socketPath: socketPath, cliPath: "/missing/spinloop"))
            #expect(Bool(false), "Expected missing CLI failure")
        } catch {
            #expect(error as? DaemonProcessError == .cliNotFound)
        }
        #expect(launcher.launches.isEmpty)
    }

    @Test func testStopRequiresConfirmationAndStopsOnlyOwnedChild() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        defer { process.finish() }
        let (controller, _) = try await startController(process: process, socketPath: socketPath)

        do {
            try await controller.stop(confirmed: false)
            #expect(Bool(false), "Expected confirmation requirement")
        } catch {
            #expect(error as? DaemonProcessError == .confirmationRequired)
        }
        #expect(process.terminateCount == 0)
        #expect(controller.state == .running)

        try await controller.stop(confirmed: true)
        #expect(process.terminateCount == 1)
        #expect(controller.state == .idle)
        #expect(controller.processIdentifier == nil)

        do {
            try await controller.stop(confirmed: true)
            #expect(Bool(false), "Expected no-owned-child failure")
        } catch {
            #expect(error as? DaemonProcessError == .notRunning)
        }
        #expect(process.terminateCount == 1)
    }

    @Test func testShutdownStopsOwnedChildWithoutConfirmation() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        defer { process.finish() }
        let (controller, _) = try await startController(process: process, socketPath: socketPath)

        try await controller.shutdown()

        #expect(process.terminateCount == 1)
        #expect(controller.state == .idle)
    }

    @Test func testStopEscalatesOnlyForSameChild() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        process.ignoresTermination = true
        defer { process.finish() }
        let (controller, _) = try await startController(process: process, socketPath: socketPath)

        try await controller.stop(confirmed: true)

        #expect(process.terminateCount == 1)
        #expect(process.killCount == 1)
        #expect(controller.state == .idle)
    }

    @Test func testPIDChangeDoesNotSignalProcess() async throws {
        let (directory, socketPath) = try temporarySocketPath()
        defer { try? FileManager.default.removeItem(at: directory) }
        let process = FakeDaemonProcess()
        defer { process.finish() }
        let (controller, _) = try await startController(process: process, socketPath: socketPath)
        process.changeIdentifier(9999)

        try await controller.shutdown()

        #expect(process.terminateCount == 0)
        #expect(process.killCount == 0)
        #expect(controller.state == .idle)
    }

    @Test func testFoundationProcessDrainsOutput() throws {
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/echo")
        process.arguments = ["daemon-output"]
        process.standardOutput = output
        process.standardError = error
        try process.run()
        let adapter = FoundationDaemonProcess(process: process, standardOutput: output, standardError: error)
        _ = adapter.waitUntilExit()
        for _ in 0..<20 {
            if adapter.capturedOutput.contains("daemon-output") { break }
            Thread.sleep(forTimeInterval: 0.005)
        }
        #expect(adapter.capturedOutput.contains("daemon-output"))
    }
}
