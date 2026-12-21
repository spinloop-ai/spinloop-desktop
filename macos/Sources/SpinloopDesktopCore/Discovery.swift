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
            throw DiscoveryError.malformedConfiguration(error.localizedDescription)
        }
        let document: ConfigDocument
        do {
            document = try JSONDecoder().decode(ConfigDocument.self, from: data)
        } catch {
            throw DiscoveryError.malformedConfiguration("\(path): \(error.localizedDescription)")
        }
        return (document.aliases ?? [:])
            .map { Alias(name: $0.key, reference: $0.value) }
            .sorted { $0.name < $1.name }
    }
}

public enum CLIDiscovery {
    public static func resolve(
        explicit: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String? = nil,
        fileManager: FileManager = .default
    ) throws -> URL {
        let configured = explicit ?? environment["SPINLOOP_CLI_PATH"] ?? environment["SPINLOOP_CLI"]
        if let configured, !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard fileManager.isExecutableFile(atPath: configured) else {
                throw DiscoveryError.cliNotExecutable(configured)
            }
            return URL(fileURLWithPath: configured)
        }

        let homeDirectory = home ?? NSHomeDirectory()
        var candidates = [
            "/usr/local/bin/spinloop",
            "/opt/homebrew/bin/spinloop",
            "/usr/bin/spinloop",
            (homeDirectory as NSString).appendingPathComponent(".local/bin/spinloop")
        ]
        if let path = environment["PATH"] {
            candidates.append(contentsOf: path.split(separator: ":", omittingEmptySubsequences: true).map { String($0) })
        }
        for candidate in candidates where !candidate.isEmpty && fileManager.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        throw DiscoveryError.cliNotFound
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
    func execute(executable: URL, arguments: [String], environment: [String: String]) throws -> CLIResult
}

/// Direct Process execution: no shell, profile sourcing, or PATH lookup is
/// involved once the executable URL has been resolved.
public struct ProcessCLIExecutor: CLIExecutor {
    public init() {}

    public func execute(executable: URL, arguments: [String], environment: [String: String]) throws -> CLIResult {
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
            throw DiscoveryError.cliFailed(error.localizedDescription)
        }
        process.waitUntilExit()
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = error.fileHandleForReading.readDataToEndOfFile()
        let result = CLIResult(
            status: process.terminationStatus,
            standardOutput: String(data: outputData, encoding: .utf8) ?? "",
            standardError: String(data: errorData, encoding: .utf8) ?? ""
        )
        guard result.status == 0 else {
            let message = result.standardError.isEmpty ? result.standardOutput : result.standardError
            throw DiscoveryError.cliFailed(message.isEmpty ? "exit status \(result.status)" : message)
        }
        return result
    }
}
