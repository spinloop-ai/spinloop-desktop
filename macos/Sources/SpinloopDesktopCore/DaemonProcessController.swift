import Foundation
import Darwin

public protocol DaemonProcess: AnyObject, Sendable {
    var processIdentifier: Int32 { get }
    var isRunning: Bool { get }
    func waitUntilExit() -> Int32
    func terminate()
    func kill()
}

public protocol DaemonProcessLaunching: Sendable {
    func launch(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]
    ) throws -> any DaemonProcess
}

public enum DaemonProcessError: Error, Equatable, LocalizedError {
    case cliNotFound
    case socketAlreadyExists
    case alreadyRunning
    case startupFailed
    case notRunning
    case confirmationRequired
    case stopFailed

    public var errorDescription: String? {
        switch self {
        case .cliNotFound:
            return "Cannot find an executable Spinloop CLI. Choose its path in Settings."
        case .socketAlreadyExists:
            return "The daemon socket already exists. Confirm no daemon is using it, remove it manually, and retry."
        case .alreadyRunning:
            return "The app-owned daemon is already running or starting."
        case .startupFailed:
            return "The daemon did not start; check the CLI and socket settings."
        case .notRunning:
            return "There is no app-owned daemon to stop."
        case .confirmationRequired:
            return "Confirm stopping the app-owned daemon."
        case .stopFailed:
            return "The app-owned daemon did not stop cleanly."
        }
    }
}

/// Foundation's Process adapter. Output pipes are drained continuously and
/// capped; the controller never renders their contents.
public final class FoundationDaemonProcess: DaemonProcess, @unchecked Sendable {
    private let process: Process
    private let identifier: Int32
    private let lock = NSLock()
    private var output = Data()
    private var errorOutput = Data()
    private let maximumOutputBytes = 65_536

    public init(process: Process, standardOutput: Pipe, standardError: Pipe) {
        self.process = process
        self.identifier = process.processIdentifier
        drain(standardOutput, isError: false)
        drain(standardError, isError: true)
    }

    public var processIdentifier: Int32 { identifier }
    public var isRunning: Bool { process.isRunning }

    public func waitUntilExit() -> Int32 {
        process.waitUntilExit()
        return process.terminationStatus
    }

    public func terminate() {
        guard process.isRunning, process.processIdentifier == identifier else { return }
        process.terminate()
    }

    public func kill() {
        guard process.isRunning, process.processIdentifier == identifier else { return }
        _ = Darwin.kill(identifier, SIGKILL)
    }

    public var capturedOutput: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: output, as: UTF8.self)
    }

    public var capturedErrorOutput: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: errorOutput, as: UTF8.self)
    }

    private func drain(_ pipe: Pipe, isError: Bool) {
        DispatchQueue.global().async {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            self.lock.lock()
            if isError {
                let remaining = max(0, self.maximumOutputBytes - self.errorOutput.count)
                if remaining > 0 { self.errorOutput.append(data.prefix(remaining)) }
            } else {
                let remaining = max(0, self.maximumOutputBytes - self.output.count)
                if remaining > 0 { self.output.append(data.prefix(remaining)) }
            }
            self.lock.unlock()
        }
    }
}

public struct FoundationDaemonProcessLauncher: DaemonProcessLaunching, Sendable {
    public init() {}

    public func launch(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]
    ) throws -> any DaemonProcess {
        let process = Process()
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.executableURL = executableURL
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = standardOutput
        process.standardError = standardError
        try process.run()
        return FoundationDaemonProcess(
            process: process,
            standardOutput: standardOutput,
            standardError: standardError
        )
    }
}

@MainActor
public protocol DaemonProcessControlling: AnyObject, Sendable {
    var state: DaemonProcessController.State { get }
    var processIdentifier: Int32? { get }
    var isDaemonRunning: Bool { get }
    func start(
        connection: ResolvedDaemonConnection,
        environment: [String: String]
    ) async throws
    func stop(confirmed: Bool) async throws
    func shutdown() async throws
}

@MainActor
public final class DaemonProcessController: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case starting
        case running
        case stopping
    }

    public private(set) var state: State = .idle
    public private(set) var processIdentifier: Int32?

    private let launcher: any DaemonProcessLaunching
    private let readinessProbe: (String) async throws -> Bool
    private let readinessTimeout: TimeInterval
    private let readinessIntervalNanoseconds: UInt64
    private let terminationTimeout: TimeInterval
    private let terminationPollIntervalNanoseconds: UInt64
    private var process: (any DaemonProcess)?
    private var ownedProcessIdentifier: Int32?
    private var monitor: Task<Void, Never>?

    public init(
        launcher: (any DaemonProcessLaunching)? = nil,
        readinessProbe: ((String) async throws -> Bool)? = nil,
        readinessTimeout: TimeInterval = 5,
        readinessIntervalNanoseconds: UInt64 = 50_000_000,
        terminationTimeout: TimeInterval = 2,
        terminationPollIntervalNanoseconds: UInt64 = 20_000_000
    ) {
        self.launcher = launcher ?? FoundationDaemonProcessLauncher()
        self.readinessProbe = readinessProbe ?? Self.probeReadiness
        self.readinessTimeout = readinessTimeout
        self.readinessIntervalNanoseconds = readinessIntervalNanoseconds
        self.terminationTimeout = terminationTimeout
        self.terminationPollIntervalNanoseconds = terminationPollIntervalNanoseconds
    }

    deinit {
        monitor?.cancel()
        if let process, process.isRunning {
            process.terminate()
        }
    }

    public var isDaemonRunning: Bool { state == .running }

    /// Launches only a new child. An existing socket is never removed or
    /// adopted, and a failed start cleans up only the child just launched.
    public func start(
        connection: ResolvedDaemonConnection,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) async throws {
        guard state == .idle else { throw DaemonProcessError.alreadyRunning }
        guard !FileManager.default.fileExists(atPath: connection.socketPath) else {
            throw DaemonProcessError.socketAlreadyExists
        }
        guard let executable = try Self.resolveCLIPath(
            configured: connection.cliPath,
            environment: environment
        ) else {
            throw DaemonProcessError.cliNotFound
        }

        state = .starting
        var launched: (any DaemonProcess)?
        do {
            var childEnvironment = environment
            childEnvironment["SPINLOOP_CONFIG_DIR"] = connection.configurationDirectory
            let child = try launcher.launch(
                executableURL: URL(fileURLWithPath: executable),
                arguments: ["daemon", "--api-socket", connection.socketPath],
                environment: childEnvironment
            )
            launched = child
            process = child
            processIdentifier = child.processIdentifier
            ownedProcessIdentifier = child.processIdentifier
            try await waitForReadiness(child: child, socketPath: connection.socketPath)
            guard process === child, state == .starting, !Task.isCancelled else {
                throw CancellationError()
            }
            state = .running
            startMonitor(for: child)
        } catch {
            if let child = launched, child.isRunning {
                child.terminate()
                _ = await Task.detached { child.waitUntilExit() }.value
            }
            process = nil
            processIdentifier = nil
            ownedProcessIdentifier = nil
            state = .idle
            if error is CancellationError { throw error }
            if let processError = error as? DaemonProcessError { throw processError }
            throw DaemonProcessError.startupFailed
        }
    }

    /// Stops only the retained child. Confirmation is a policy boundary; the
    /// controller has no daemon client and therefore cannot issue an engine
    /// stop-all request.
    public func stop(confirmed: Bool) async throws {
        guard confirmed else { throw DaemonProcessError.confirmationRequired }
        guard let child = process, state != .idle else { throw DaemonProcessError.notRunning }
        try await terminateChild(child)
    }

    /// Application shutdown uses the same ownership boundary but does not
    /// require the menu confirmation.
    public func shutdown() async throws {
        guard let child = process else { return }
        try await terminateChild(child)
    }

    private func terminateChild(_ child: any DaemonProcess) async throws {
        state = .stopping
        monitor?.cancel()
        monitor = nil
        guard let identifier = ownedProcessIdentifier, child.processIdentifier == identifier else {
            clearOwnership(of: child)
            return
        }
        if child.isRunning { child.terminate() }
        await waitForExit(child, timeout: terminationTimeout)
        if child.isRunning {
            guard child.processIdentifier == identifier else {
                clearOwnership(of: child)
                return
            }
            child.kill()
            await waitForExit(child, timeout: terminationTimeout)
        }
        guard !child.isRunning else {
            if process === child { state = .running }
            throw DaemonProcessError.stopFailed
        }
        clearOwnership(of: child)
    }

    private func waitForExit(_ child: any DaemonProcess, timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while child.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: max(1, terminationPollIntervalNanoseconds))
        }
    }

    private func clearOwnership(of child: any DaemonProcess) {
        guard process === child else { return }
        process = nil
        processIdentifier = nil
        ownedProcessIdentifier = nil
        state = .idle
    }

    private func waitForReadiness(child: any DaemonProcess, socketPath: String) async throws {
        let deadline = Date().addingTimeInterval(readinessTimeout)
        while Date() < deadline {
            if Task.isCancelled { throw CancellationError() }
            guard child.isRunning else { throw DaemonProcessError.startupFailed }
            do {
                if try await readinessProbe(socketPath) { return }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A daemon requiring authentication can still return an HTTP
                // response; the production probe treats any response as ready.
            }
            try await Task.sleep(nanoseconds: readinessIntervalNanoseconds)
        }
        throw DaemonProcessError.startupFailed
    }

    private func startMonitor(for child: any DaemonProcess) {
        monitor?.cancel()
        monitor = Task { @MainActor [weak self] in
            _ = await Task.detached { child.waitUntilExit() }.value
            guard let self, self.process === child, self.state == .running else { return }
            self.process = nil
            self.processIdentifier = nil
            self.ownedProcessIdentifier = nil
            self.state = .idle
        }
    }

    private static func probeReadiness(_ socketPath: String) async throws -> Bool {
        do {
            let transport = try UnixDomainSocketHTTPTransport(
                socketPath: socketPath,
                timeout: 0.25,
                maximumResponseSize: 1024
            )
            var request = URLRequest(url: URL(string: "http://localhost/v1/engines")!)
            request.httpMethod = "GET"
            _ = try await transport.data(for: request)
            return true
        } catch {
            return false
        }
    }

    private static func resolveCLIPath(
        configured: String?,
        environment: [String: String]
    ) throws -> String? {
        if let configured = configured?.trimmingCharacters(in: .whitespacesAndNewlines), !configured.isEmpty {
            if configured.contains("/") {
                guard isExecutable(configured) else { throw DaemonProcessError.cliNotFound }
                return configured
            }
            if let resolved = firstExecutable(named: configured, in: environment["PATH"]) {
                return resolved
            }
            throw DaemonProcessError.cliNotFound
        }

        let known = [
            "/opt/homebrew/bin/spinloop",
            "/usr/local/bin/spinloop",
            "/usr/bin/spinloop",
            (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin/spinloop")
        ]
        if let known = known.first(where: isExecutable) { return known }
        return firstExecutable(named: "spinloop", in: environment["PATH"])
    }

    private static func firstExecutable(named name: String, in pathValue: String?) -> String? {
        guard let pathValue else { return nil }
        for directory in pathValue.split(separator: ":", omittingEmptySubsequences: false) {
            let candidate = (directory as NSString).appendingPathComponent(name)
            if isExecutable(candidate) { return candidate }
        }
        return nil
    }

    private static func isExecutable(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              FileManager.default.isExecutableFile(atPath: path) else {
            return false
        }
        return true
    }
}

@MainActor
extension DaemonProcessController: DaemonProcessControlling {}
