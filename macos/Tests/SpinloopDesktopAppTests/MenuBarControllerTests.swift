import Foundation
import XCTest
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

final class FakeDaemonClient: DaemonClient, @unchecked Sendable {
    private let lock = NSLock()
    private var stopped: [StopRequest] = []
    private var listCountValue = 0
    var instances: [EngineInstance] = []
    var listError: Error?
    var listDelayNanoseconds: UInt64 = 0

    var stopRequests: [StopRequest] {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    var listCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return listCountValue
    }

    func listInstances() async throws -> [EngineInstance] {
        lock.lock()
        listCountValue += 1
        lock.unlock()
        if listDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: listDelayNanoseconds)
        }
        if let listError { throw listError }
        return instances
    }
    func status(instanceId: String) async throws -> EngineInstance {
        guard let instance = instances.first(where: { $0.instanceId == Optional(instanceId) }) else {
            throw DaemonClientError.invalidInstanceID
        }
        return instance
    }
    func metrics(instanceId: String) async throws -> EngineMetrics { EngineMetrics() }
    func start(_ request: StartRequest) async throws -> StartResponse {
        StartResponse(instanceId: "new-instance", state: .running)
    }
    func stop(_ request: StopRequest) async throws {
        lock.lock()
        stopped.append(request)
        lock.unlock()
    }
}

final class FakeAliasStarter: AliasStarter, @unchecked Sendable {
    private let lock = NSLock()
    private var started: [Alias] = []
    var aliases: [Alias] { started }

    func start(alias: Alias, cli: URL, configDirectory: String, daemonURL: URL) throws {
        lock.lock()
        started.append(alias)
        lock.unlock()
    }
}

@MainActor
final class MenuBarControllerTests: XCTestCase {
    private func makeController(
        client: FakeDaemonClient = FakeDaemonClient(),
        starter: FakeAliasStarter = FakeAliasStarter(),
        pollingIntervalNanoseconds: UInt64 = 5_000_000_000
    ) -> (MenuBarController, FakeDaemonClient, FakeAliasStarter, UserDefaults) {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        let controller = MenuBarController(
            client: client,
            starter: starter,
            defaults: defaults,
            environment: [:],
            pollingIntervalNanoseconds: pollingIntervalNanoseconds
        )
        return (controller, client, starter, defaults)
    }

    func testStopAllWithoutConfirmationSendsNothing() async {
        let (controller, client, _, _) = makeController()
        await controller.stopAll(confirmed: false).value
        XCTAssertTrue(client.stopRequests.isEmpty)
        XCTAssertTrue(controller.errorMessage?.contains("confirmation") == true)
    }

    func testConfirmedStopAllAndInstanceStopAreExplicit() async throws {
        let (controller, client, _, _) = makeController()
        await controller.stopAll(confirmed: true).value
        await controller.stopInstance("instance-1").value
        await controller.stopInstance(" ").value
        XCTAssertEqual(client.stopRequests.count, 2)
        XCTAssertEqual(client.stopRequests[0].all, true)
        XCTAssertEqual(client.stopRequests[1].instanceId, "instance-1")
    }

    func testPollingRefreshesPeriodically() async {
        let client = FakeDaemonClient()
        let (controller, _, _, _) = makeController(client: client, pollingIntervalNanoseconds: 1_000_000)
        controller.start()
        defer { controller.stopPolling() }
        try? await Task.sleep(nanoseconds: 200_000_000)
        controller.stopPolling()
        XCTAssertGreaterThanOrEqual(client.listCount, 2)
    }

    func testNewerRefreshCancelsSupersededSnapshot() async {
        let client = FakeDaemonClient()
        client.listDelayNanoseconds = 200_000_000
        client.instances = [EngineInstance(instanceId: "old", state: .running)]
        let (controller, _, _, _) = makeController(client: client)
        let first = controller.refresh()
        client.instances = [EngineInstance(instanceId: "new", state: .running)]
        let second = controller.refresh()
        await first.value
        await second.value
        XCTAssertEqual(controller.instances.compactMap(\.instanceId), ["new"])
    }

    func testRefreshMarksPreviousInstancesStaleOnFailure() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _, _) = makeController(client: client)
        await controller.refresh().value
        XCTAssertFalse(controller.stale)
        XCTAssertTrue(controller.menu.items.contains { $0.title == "Identity: Unavailable" })
        client.listError = DaemonClientError.httpStatus(500, "unavailable")
        await controller.refresh().value
        XCTAssertTrue(controller.stale)
        XCTAssertEqual(controller.instances.count, 1)
        XCTAssertTrue(controller.menu.items.contains { $0.title == "Stale data — last refresh failed" })
    }

    func testMissingInstanceIDDoesNotEnableStop() async {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: nil, state: .running)]
        let (controller, _, _, _) = makeController(client: client)
        await controller.refresh().value
        XCTAssertFalse(controller.menu.items.contains { $0.title.hasPrefix("Stop ") && $0.title != "Stop All Engines…" })
        XCTAssertTrue(controller.menu.items.contains { $0.title.hasPrefix("Unavailable") })
    }

    func testRegisteredAliasesBecomeMenuControls() throws {
        let (controller, _, _, defaults) = makeController()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(#"{"aliases":{"zeta":"/tmp/Z","alpha":"/tmp/A"}}"#.utf8).write(to: directory.appendingPathComponent("config.json"))
        defaults.set(directory.path, forKey: AppSettings.configDirectoryKey)
        controller.reloadAliases()
        XCTAssertEqual(controller.aliases.map(\.name), ["alpha", "zeta"])
        XCTAssertTrue(controller.menu.items.contains { $0.title == "Start alpha" })
        XCTAssertTrue(controller.menu.items.contains { $0.title == "Start zeta" })
    }

    func testEmptyAliasStateIsRendered() {
        let (controller, _, _, defaults) = makeController()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults.set(directory.path, forKey: AppSettings.configDirectoryKey)
        controller.reloadAliases()
        XCTAssertTrue(controller.aliases.isEmpty)
        XCTAssertTrue(controller.menu.items.contains { $0.title == "No registered aliases" })
    }
}
