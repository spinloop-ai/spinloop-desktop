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
    private let startupRetryTimeoutNanoseconds: UInt64
    private let startupInitialBackoffNanoseconds: UInt64
    private let monotonicNow: @Sendable () -> UInt64
    private let sleep: @Sendable (UInt64) async throws -> Void
    private var process: (any DaemonProcess)?
    private var ownedProcessIdentifier: Int32?
    private var monitor: Task<Void, Never>?

    public convenience init(
        launcher: (any DaemonProcessLaunching)? = nil,
        readinessProbe: ((String) async throws -> Bool)? = nil,
        readinessTimeout: TimeInterval = 5,
        readinessIntervalNanoseconds: UInt64 = 50_000_000,
        terminationTimeout: TimeInterval = 2,
        terminationPollIntervalNanoseconds: UInt64 = 20_000_000
    ) {
        self.init(
            launcher: launcher,
            readinessProbe: readinessProbe,
            readinessTimeout: readinessTimeout,
            readinessIntervalNanoseconds: readinessIntervalNanoseconds,
            terminationTimeout: terminationTimeout,
            terminationPollIntervalNanoseconds: terminationPollIntervalNanoseconds,
            startupRetryTimeoutNanoseconds: 30_000_000_000,
            startupInitialBackoffNanoseconds: 250_000_000
        )
    }

    init(
        launcher: (any DaemonProcessLaunching)? = nil,
        readinessProbe: ((String) async throws -> Bool)? = nil,
        readinessTimeout: TimeInterval = 5,
        readinessIntervalNanoseconds: UInt64 = 50_000_000,
        terminationTimeout: TimeInterval = 2,
        terminationPollIntervalNanoseconds: UInt64 = 20_000_000,
        startupRetryTimeoutNanoseconds: UInt64,
        startupInitialBackoffNanoseconds: UInt64,
        monotonicNow: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds },
        sleep: @escaping @Sendable (UInt64) async throws -> Void = { nanoseconds in
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.launcher = launcher ?? FoundationDaemonProcessLauncher()
        self.readinessProbe = readinessProbe ?? Self.probeReadiness
        self.readinessTimeout = readinessTimeout
        self.readinessIntervalNanoseconds = readinessIntervalNanoseconds
        self.terminationTimeout = terminationTimeout
        self.terminationPollIntervalNanoseconds = terminationPollIntervalNanoseconds
        self.startupRetryTimeoutNanoseconds = startupRetryTimeoutNanoseconds
        self.startupInitialBackoffNanoseconds = startupInitialBackoffNanoseconds
        self.monotonicNow = monotonicNow
        self.sleep = sleep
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
        guard let executable = try CLIDiscovery.resolve(
            configured: connection.cliPath,
            environment: environment
        ) else {
            throw DaemonProcessError.cliNotFound
        }

        state = .starting
        let retryDeadline = makeDeadline(startupRetryTimeoutNanoseconds)
        let readinessTimeoutNanoseconds = UInt64(max(0, readinessTimeout * 1_000_000_000))
        var backoffNanoseconds = max(1, startupInitialBackoffNanoseconds)
        var attempt = 0
        var childEnvironment = environment
        childEnvironment["SPINLOOP_CONFIG_DIR"] = connection.configurationDirectory

        do {
            while true {
                try Task.checkCancellation()
                guard remainingTime(until: retryDeadline) > 0 else {
                    throw DaemonProcessError.startupFailed
                }
                if attempt > 0,
                   FileManager.default.fileExists(atPath: connection.socketPath) {
                    throw DaemonProcessError.socketAlreadyExists
                }
                attempt += 1

                var launched: (any DaemonProcess)?
                do {
                    let child = try launcher.launch(
                        executableURL: URL(fileURLWithPath: executable),
                        arguments: ["daemon", "--api-socket", connection.socketPath],
                        environment: childEnvironment
                    )
                    launched = child
                    process = child
                    processIdentifier = child.processIdentifier
                    ownedProcessIdentifier = child.processIdentifier
                    let readinessDeadline = min(
                        retryDeadline,
                        makeDeadline(readinessTimeoutNanoseconds)
                    )
                    try await waitForReadiness(
                        child: child,
                        socketPath: connection.socketPath,
                        deadline: readinessDeadline
                    )
                    try Task.checkCancellation()
                    guard process === child, state == .starting else {
                        throw CancellationError()
                    }
                    guard remainingTime(until: retryDeadline) > 0 else {
                        throw DaemonProcessError.startupFailed
                    }
                    state = .running
                    startMonitor(for: child)
                    return
                } catch {
                    if let child = launched {
                        await cleanupFailedAttempt(child)
                    }
                    if error is CancellationError { throw error }
                    if let processError = error as? DaemonProcessError,
                       processError != .startupFailed {
                        throw processError
                    }
                    if FileManager.default.fileExists(atPath: connection.socketPath) {
                        throw DaemonProcessError.socketAlreadyExists
                    }

                    let remaining = remainingTime(until: retryDeadline)
                    guard remaining > 0 else { throw DaemonProcessError.startupFailed }
                    try await sleep(min(backoffNanoseconds, remaining))
                    backoffNanoseconds = backoffNanoseconds > UInt64.max / 2
                        ? UInt64.max
                        : backoffNanoseconds * 2
                }
            }
        } catch {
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

    private func cleanupFailedAttempt(_ child: any DaemonProcess) async {
        if child.isRunning {
            child.terminate()
            _ = await Task.detached { child.waitUntilExit() }.value
        }
        clearAttemptOwnership(of: child)
    }

    private func clearAttemptOwnership(of child: any DaemonProcess) {
        guard process === child else { return }
        process = nil
        processIdentifier = nil
        ownedProcessIdentifier = nil
    }

    private func clearOwnership(of child: any DaemonProcess) {
        guard process === child else { return }
        clearAttemptOwnership(of: child)
        state = .idle
    }

    private func makeDeadline(_ durationNanoseconds: UInt64) -> UInt64 {
        let (deadline, overflow) = monotonicNow().addingReportingOverflow(durationNanoseconds)
        return overflow ? UInt64.max : deadline
    }

    private func remainingTime(until deadline: UInt64) -> UInt64 {
        let now = monotonicNow()
        return now < deadline ? deadline - now : 0
    }

    private func waitForReadiness(
        child: any DaemonProcess,
        socketPath: String,
        deadline: UInt64
    ) async throws {
        while monotonicNow() < deadline {
            try Task.checkCancellation()
            guard child.isRunning else { throw DaemonProcessError.startupFailed }
            var isReady = false
            do {
                isReady = try await readinessProbe(socketPath)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A daemon requiring authentication can still return an HTTP
                // response; the production probe treats any response as ready.
            }
            if isReady {
                guard monotonicNow() < deadline else {
                    throw DaemonProcessError.startupFailed
                }
                return
            }

            let remaining = remainingTime(until: deadline)
            guard remaining > 0 else { break }
            try await sleep(min(max(1, readinessIntervalNanoseconds), remaining))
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

}

@MainActor
extension DaemonProcessController: DaemonProcessControlling {}
