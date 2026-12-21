import Foundation

public struct Alias: Equatable, Sendable {
    public let name: String
    public let reference: String

    public init(name: String, reference: String) {
        self.name = name
        self.reference = reference
    }
}

public enum DiscoveryError: Error, Equatable, LocalizedError {
    case configurationDirectoryUnavailable
    case malformedConfiguration(String)
    case cliNotFound
    case cliNotExecutable(String)
    case cliFailed(String)
    case aliasResolutionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .configurationDirectoryUnavailable:
            return "Cannot locate Spinloop's configuration directory. Set SPINLOOP_CONFIG_DIR or choose a config directory in Spinloop Desktop."
        case .malformedConfiguration(let message):
            return "Cannot read Spinloop configuration: \(message)"
        case .cliNotFound:
            return "Cannot find the Spinloop CLI. Set SPINLOOP_CLI_PATH or choose the CLI in Spinloop Desktop."
        case .cliNotExecutable(let path):
            return "The configured Spinloop CLI is not executable: \(path)"
        case .cliFailed(let message):
            return "Spinloop CLI failed: \(message)"
        case .aliasResolutionFailed(let message):
            return "Cannot resolve Spinloop alias: \(message)"
        }
    }
}

public enum ConfigurationDiscovery {
    /// Resolve the same machine-local directory as Spinloop, with an explicit
    /// app/launchd override taking precedence over the environment.
    public static func directory(
        explicit: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String? = nil
    ) throws -> String {
        if let explicit, !explicit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return explicit
        }
        if let configured = environment["SPINLOOP_CONFIG_DIR"], !configured.isEmpty {
            return configured
        }
        if let xdg = environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
            return (xdg as NSString).appendingPathComponent("spinloop")
        }
        let homeDirectory = home ?? NSHomeDirectory()
        guard !homeDirectory.isEmpty else {
            throw DiscoveryError.configurationDirectoryUnavailable
        }
        return (homeDirectory as NSString).appendingPathComponent(".config/spinloop")
    }
}

private struct ConfigDocument: Decodable {
    let aliases: [String: String]?
}

public enum AliasStore {
    /// Read the alias registry without modifying it. A missing config file is
    /// an empty registry, matching Spinloop's first-run behaviour.
    public static func load(directory: String, fileManager: FileManager = .default) throws -> [Alias] {
        let path = (directory as NSString).appendingPathComponent("config.json")
        guard fileManager.fileExists(atPath: path) else {
            return []
        }
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw DiscoveryError.malformedConfiguration("\(path): configuration is unreadable")
        }
        let document: ConfigDocument
        do {
            document = try JSONDecoder().decode(ConfigDocument.self, from: data)
        } catch {
            // JSON decoder descriptions can contain key paths and values. Keep
            // them out of menu errors, which may be rendered alongside secrets.
            throw DiscoveryError.malformedConfiguration("\(path): invalid configuration")
        }
        return (document.aliases ?? [:])
            .map { Alias(name: $0.key, reference: $0.value) }
            .sorted { $0.name < $1.name }
    }
}

public enum CLIDiscovery {
    private static let executableName = "spinloop"

    public static func resolve(
        explicit: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String? = nil,
        fileManager: FileManager = .default,
        knownLocations: [String]? = nil
    ) throws -> URL {
        let configured = explicit ?? environment["SPINLOOP_CLI_PATH"] ?? environment["SPINLOOP_CLI"]
        if let configured, !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard isExecutable(fileManager, atPath: configured) else {
                throw DiscoveryError.cliNotExecutable(configured)
            }
            return URL(fileURLWithPath: configured)
        }

        let homeDirectory = home ?? NSHomeDirectory()
        let locations = knownLocations ?? [
            "/usr/local/bin/\(executableName)",
            "/opt/homebrew/bin/\(executableName)",
            "/usr/bin/\(executableName)",
            (homeDirectory as NSString).appendingPathComponent(".local/bin/\(executableName)")
        ]
        var candidates = locations
        if let path = environment["PATH"] {
            // PATH contains directories, not executable paths. Keep empty
            // entries out: an empty PATH must not turn into the current
            // directory or accidentally select an unrelated executable.
            candidates.append(contentsOf: path.split(separator: ":", omittingEmptySubsequences: true).map {
                (String($0) as NSString).appendingPathComponent(executableName)
            })
        }
        for candidate in candidates where !candidate.isEmpty && isExecutable(fileManager, atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        throw DiscoveryError.cliNotFound
    }

    private static func isExecutable(_ fileManager: FileManager, atPath path: String) -> Bool {
        // Homebrew and user-local installations commonly symlink the CLI.
        // Validate the resolved target, while still rejecting directories and
        // non-executable files.
        let resolvedPath = (path as NSString).resolvingSymlinksInPath
        guard fileManager.isExecutableFile(atPath: resolvedPath) else { return false }
        guard let attributes = try? fileManager.attributesOfItem(atPath: resolvedPath) else { return false }
        return (attributes[.type] as? FileAttributeType) == .typeRegular
    }
}

public struct CLIResult: Equatable, Sendable {
    public let status: Int32
    public let standardOutput: String
    public let standardError: String

    public init(status: Int32, standardOutput: String = "", standardError: String = "") {
        self.status = status
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}

public protocol CLIExecutor: Sendable {
    func execute(executable: URL, arguments: [String], environment: [String: String]) async throws -> CLIResult
}

/// A process failure carries only non-sensitive context. Raw stdout/stderr is
/// deliberately not retained in the error, so every CLI output is treated as
/// potentially sensitive regardless of whether it names a credential.
final class CLIProcessFailure: Error, LocalizedError, CustomStringConvertible, @unchecked Sendable {
    let reason: String

    init(reason: String) {
        self.reason = reason
    }

    var errorDescription: String? {
        "\(reason); CLI output was withheld"
    }

    var description: String {
        errorDescription ?? reason
    }
}

private final class CLIOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Data()

    func append(_ data: Data) {
        lock.lock()
        value.append(data)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// Direct Process execution: no shell, profile sourcing, or PATH lookup is
/// involved once the executable URL has been resolved. The blocking process
/// work runs on a detached queue, while both pipes are drained concurrently;
/// waiting for exit before reading either pipe can deadlock on a full pipe.
public struct ProcessCLIExecutor: CLIExecutor {
    public init() {}

    public func execute(executable: URL, arguments: [String], environment: [String: String]) async throws -> CLIResult {
        try await withCheckedThrowingContinuation { continuation in
            Task.detached {
                do {
                    let result = try Self.executeBlocking(
                        executable: executable,
                        arguments: arguments,
                        environment: environment
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func executeBlocking(executable: URL, arguments: [String], environment: [String: String]) throws -> CLIResult {
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = output
        process.standardError = error
        do {
            try process.run()
        } catch {
            // Process launch errors can include an executable path or other
            // arbitrary text. Keep the public failure non-sensitive as well.
            throw CLIProcessFailure(reason: "could not start CLI")
        }

        let outputBuffer = CLIOutputBuffer()
        let errorBuffer = CLIOutputBuffer()
        let readers = DispatchGroup()
        readers.enter()
        DispatchQueue.global().async {
            outputBuffer.append(output.fileHandleForReading.readDataToEndOfFile())
            readers.leave()
        }
        readers.enter()
        DispatchQueue.global().async {
            errorBuffer.append(error.fileHandleForReading.readDataToEndOfFile())
            readers.leave()
        }
        process.waitUntilExit()
        readers.wait()

        let status = process.terminationStatus
        let reason = process.terminationReason == .exit ? "exit status \(status)" : "termination reason \(process.terminationReason.rawValue)"
        guard status == 0, process.terminationReason == .exit else {
            throw CLIProcessFailure(reason: reason)
        }
        return CLIResult(
            status: status,
            standardOutput: String(decoding: outputBuffer.snapshot(), as: UTF8.self),
            standardError: String(decoding: errorBuffer.snapshot(), as: UTF8.self)
        )
    }
}
