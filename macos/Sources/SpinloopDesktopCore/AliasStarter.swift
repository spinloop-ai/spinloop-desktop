import Foundation

public protocol AliasStarter: Sendable {
    func start(alias: Alias) async throws -> AliasStartResponse
}

/// Starts a daemon-local alias through the configured daemon client. The app
/// deliberately sends only the alias name; the daemon owns source resolution,
/// deployment derivation, environment handling, and engine credentials.
public struct DaemonAliasStarter: AliasStarter {
    private let client: any DaemonClient

    public init(client: any DaemonClient) {
        self.client = client
    }

    public func start(alias: Alias) async throws -> AliasStartResponse {
        try await client.startAlias(alias: alias.name)
    }
}
