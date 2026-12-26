import Foundation

/// An alias reported by the daemon. `reference` is retained for source
/// compatibility with callers that already have one; daemon listing does not
/// require or export a local reference.
public struct Alias: Equatable, Sendable {
    public let name: String
    public let reference: String
    public let status: String

    public init(name: String, reference: String = "", status: String = "ok") {
        self.name = name
        self.reference = reference
        self.status = status
    }
}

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
        guard alias.status == "ok" else {
            throw DaemonClientError.invalidAlias("")
        }
        return try await client.startAlias(alias: alias.name)
    }
}
