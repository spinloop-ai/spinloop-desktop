import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite(.serialized)
@MainActor
struct DaemonProcessControllerIntegrationTests {
    /// Set SPINLOOP_TEST_CLI to a core binary built with UDS support for the
    /// real lifecycle check. Ordinary Swift CI remains self-contained.
    @Test func testAppOwnedDaemonServesAndStopsOverUDS() async throws {
        guard let cliPath = ProcessInfo.processInfo.environment["SPINLOOP_TEST_CLI"],
              FileManager.default.isExecutableFile(atPath: cliPath) else {
            return
        }
        // Keep the filesystem socket short enough for sockaddr_un.sun_path.
        let root = URL(fileURLWithPath: "/tmp").appendingPathComponent("spinloop-uds-\(UUID().uuidString.prefix(8))")
        let configuration = root.appendingPathComponent("config")
        try FileManager.default.createDirectory(
            at: configuration,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let socketPath = configuration.appendingPathComponent("daemon/spinloop.sock").path
        let connection = ResolvedDaemonConnection(
            configurationDirectory: configuration.path,
            cliPath: cliPath,
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let controller = DaemonProcessController(
            readinessTimeout: 10,
            readinessIntervalNanoseconds: 50_000_000,
            terminationTimeout: 2,
            terminationPollIntervalNanoseconds: 20_000_000
        )

        do {
            var environment = ProcessInfo.processInfo.environment
            environment.removeValue(forKey: "SPINLOOP_API_TOKEN")
            try await controller.start(connection: connection, environment: environment)
            #expect(controller.state == .running)

            let client = try DaemonClientFactory.makeClient(connection: connection)
            let instances = try await client.listInstances()
            #expect(instances.isEmpty)

            try await controller.stop(confirmed: true)
            #expect(controller.state == .idle)
            for _ in 0..<20 {
                if !FileManager.default.fileExists(atPath: socketPath) { break }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            #expect(!FileManager.default.fileExists(atPath: socketPath))
        } catch {
            try? await controller.shutdown()
            throw error
        }
    }
}
