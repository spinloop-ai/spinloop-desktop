import Foundation

/// Supplies daemon authentication exclusively from the process environment.
/// The environment is an immutable, in-memory snapshot; tokens are never read
/// from Spinloop configuration, persisted, or written to logs.
public struct ProcessDaemonTokenProvider: DaemonTokenProviding, Sendable {
    private let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
    }

    public func token() async throws -> String? {
        guard let value = environment["SPINLOOP_API_TOKEN"], !value.isEmpty else {
            return nil
        }
        return value
    }
}
