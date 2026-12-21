import Foundation

/// Resolves daemon authentication from the same process/.env/ENV layering used
/// by alias start. The provider keeps only in-memory configuration snapshots;
/// tokens are never written to UserDefaults, configuration files, or logs.
public final class LayeredDaemonTokenProvider: DaemonTokenProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let resolver: SpinloopAliasResolver
    private var environment: [String: String]
    private var configDirectory: String
    private var selectedAlias: Alias?

    public init(
        environment: [String: String],
        configDirectory: String,
        resolver: SpinloopAliasResolver = SpinloopAliasResolver()
    ) {
        self.resolver = resolver
        self.environment = environment
        self.configDirectory = configDirectory
    }

    public func update(configDirectory: String) {
        lock.lock()
        self.configDirectory = configDirectory
        selectedAlias = nil
        lock.unlock()
    }

    public func select(alias: Alias?) {
        lock.lock()
        selectedAlias = alias
        lock.unlock()
    }

    public func token() async throws -> String? {
        let snapshot = contextSnapshot()
        let environment = snapshot.environment
        let configDirectory = snapshot.configDirectory
        let selectedAlias = snapshot.selectedAlias

        do {
            if let selectedAlias {
                return try await token(for: selectedAlias, environment: environment, configDirectory: configDirectory)
            }

            let aliases = try AliasStore.load(directory: configDirectory)
            if aliases.isEmpty {
                try resolver.validateProcessEnvironment(environment)
                return nonEmpty(environment["SPINLOOP_API_TOKEN"])
            }

            // With no selected alias, do not guess between different daemon
            // credentials. A single alias is unambiguous; multiple aliases may
            // share a token, but differing (or missing) values fail closed.
            var resolved: [String?] = []
            for alias in aliases {
                let variables = try await resolver.resolveEnvironment(
                    alias: alias,
                    configDirectory: configDirectory,
                    environment: environment
                )
                resolved.append(nonEmpty(variables["SPINLOOP_API_TOKEN"]))
            }
            guard let first = resolved.first else { return nil }
            guard resolved.allSatisfy({ $0 == first }) else {
                throw DaemonClientError.ambiguousToken
            }
            return first
        } catch let error as DaemonClientError {
            throw error
        } catch {
            // Resolution errors can contain paths, URLs, or response details.
            // The client exposes only this generic, non-sensitive diagnostic.
            throw DaemonClientError.tokenResolutionFailed
        }
    }

    private func contextSnapshot() -> (environment: [String: String], configDirectory: String, selectedAlias: Alias?) {
        lock.lock()
        defer { lock.unlock() }
        return (environment, configDirectory, selectedAlias)
    }

    private func token(
        for alias: Alias,
        environment: [String: String],
        configDirectory: String
    ) async throws -> String? {
        let variables = try await resolver.resolveEnvironment(
            alias: alias,
            configDirectory: configDirectory,
            environment: environment
        )
        return nonEmpty(variables["SPINLOOP_API_TOKEN"])
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}
