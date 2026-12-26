import Foundation

public enum DiscoveryError: Error, Equatable, LocalizedError {
    case configurationDirectoryUnavailable

    public var errorDescription: String? {
        switch self {
        case .configurationDirectoryUnavailable:
            return "Cannot locate Spinloop's configuration directory. Set SPINLOOP_CONFIG_DIR or choose a config directory in Spinloop Desktop."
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
