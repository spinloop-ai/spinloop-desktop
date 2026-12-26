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

    public var errorDescription: String? {
        switch self {
        case .configurationDirectoryUnavailable:
            return "Cannot locate Spinloop's configuration directory. Set SPINLOOP_CONFIG_DIR or choose a config directory in Spinloop Desktop."
        case .malformedConfiguration(let message):
            return "Cannot read Spinloop configuration: \(message)"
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
