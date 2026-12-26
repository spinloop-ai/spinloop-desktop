import Foundation

/// The non-credential connection values exposed by the desktop Settings window.
/// Tokens deliberately do not belong to this value or to app preferences.
public struct DaemonConnectionSettings: Equatable, Sendable {
    public var cliPath: String?
    public var configurationDirectory: String?
    public var socketPath: String?
    public var daemonURL: String?

    public init(
        cliPath: String? = nil,
        configurationDirectory: String? = nil,
        socketPath: String? = nil,
        daemonURL: String? = nil
    ) {
        self.cliPath = cliPath
        self.configurationDirectory = configurationDirectory
        self.socketPath = socketPath
        self.daemonURL = daemonURL
    }
}

public enum DaemonEndpoint: Equatable, Sendable {
    case unix(socketPath: String)
    case http(baseURL: URL)
}

public struct ResolvedDaemonConnection: Equatable, Sendable {
    public let configurationDirectory: String
    public let cliPath: String?
    /// The UDS path used by the app-owned daemon launcher, even when an HTTP
    /// override is currently selected for client requests.
    public let socketPath: String
    public let endpoint: DaemonEndpoint

    public init(
        configurationDirectory: String,
        cliPath: String?,
        socketPath: String,
        endpoint: DaemonEndpoint
    ) {
        self.configurationDirectory = configurationDirectory
        self.cliPath = cliPath
        self.socketPath = socketPath
        self.endpoint = endpoint
    }
}

public enum DaemonConnectionError: Error, Equatable, LocalizedError {
    case invalidSocketPath
    case invalidDaemonURL

    public var errorDescription: String? {
        switch self {
        case .invalidSocketPath:
            return "Invalid Unix socket path. Choose a filesystem socket path."
        case .invalidDaemonURL:
            return "Invalid daemon URL. Use an HTTP(S) URL without credentials, query, or fragment."
        }
    }
}

public enum DaemonConnectionResolver {
    public static func resolve(
        settings: DaemonConnectionSettings = DaemonConnectionSettings(),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String? = nil
    ) throws -> ResolvedDaemonConnection {
        let configurationDirectory = try ConfigurationDiscovery.directory(
            explicit: settings.configurationDirectory,
            environment: environment,
            home: home
        )
        let socketPath = try socketPath(
            configured: settings.socketPath,
            configurationDirectory: configurationDirectory
        )
        let endpoint: DaemonEndpoint
        if let rawURL = nonBlank(settings.daemonURL) {
            endpoint = .http(baseURL: try httpURL(rawURL))
        } else {
            endpoint = .unix(socketPath: socketPath)
        }
        return ResolvedDaemonConnection(
            configurationDirectory: configurationDirectory,
            cliPath: nonBlank(settings.cliPath),
            socketPath: socketPath,
            endpoint: endpoint
        )
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func socketPath(configured: String?, configurationDirectory: String) throws -> String {
        guard let configured = nonBlank(configured) else {
            return (configurationDirectory as NSString).appendingPathComponent("daemon/spinloop.sock")
        }
        return try parseSocketPath(configured)
    }

    /// Accepts the same filesystem and `unix:`/`unix://` forms as the core
    /// client. No URL authority is interpreted as a hostname for UDS.
    public static func parseSocketPath(_ raw: String) throws -> String {
        guard let value = nonBlank(raw) else { throw DaemonConnectionError.invalidSocketPath }
        let path: String
        if value.hasPrefix("unix://") {
            path = String(value.dropFirst("unix://".count))
        } else if value.hasPrefix("unix:") {
            path = String(value.dropFirst("unix:".count))
        } else {
            path = value
        }
        let isUnixForm = value.hasPrefix("unix://") || value.hasPrefix("unix:")
        guard !path.isEmpty,
              !path.contains("\0"),
              !path.hasPrefix("@"),
              !path.contains("?"),
              !path.contains("#"),
              !path.contains("@"),
              isUnixForm || !value.contains("://") else {
            throw DaemonConnectionError.invalidSocketPath
        }
        return path
    }

    private static func httpURL(_ raw: String) throws -> URL {
        guard let components = URLComponents(string: raw),
              let url = components.url else {
            throw DaemonConnectionError.invalidDaemonURL
        }
        do {
            try URLSessionDaemonClient.preflightDaemonURL(url)
        } catch let error as DaemonClientError {
            if case .remoteHTTPURL = error { throw error }
            throw DaemonConnectionError.invalidDaemonURL
        } catch {
            throw DaemonConnectionError.invalidDaemonURL
        }
        return url
    }
}
