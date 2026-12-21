import Foundation

public protocol AliasStarter: Sendable {
    func start(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        daemonURL: URL,
        environment: [String: String]
    ) async throws -> StartResponse
}

/// Resolves the selected machine-local alias and asks the configured daemon to
/// start it. No engine process is launched by the app: the daemon owns the
/// instance lifecycle and returns its instanceId in StartResponse.
public struct DaemonAliasStarter: AliasStarter {
    private let resolver: any AliasResolving
    private let transport: (any HTTPTransport)?

    public init(
        resolver: any AliasResolving = SpinloopAliasResolver(),
        transport: (any HTTPTransport)? = nil
    ) {
        self.resolver = resolver
        self.transport = transport
    }

    public func start(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        daemonURL: URL,
        environment: [String: String]
    ) async throws -> StartResponse {
        let resolution = try await Task.detached {
            try await resolver.resolveWithEnvironment(
                alias: alias,
                cli: cli,
                configDirectory: configDirectory,
                environment: environment
            )
        }.value
        let client = URLSessionDaemonClient(
            baseURL: daemonURL,
            tokenProvider: StaticDaemonTokenProvider(resolution.environment["SPINLOOP_API_TOKEN"]),
            transport: transport ?? URLSessionHTTPTransport()
        )
        return try await client.start(resolution.request)
    }
}
