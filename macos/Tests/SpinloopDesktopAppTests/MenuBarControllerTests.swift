import Foundation
import XCTest
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private final class ControllerTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.lock()
        recorded.append(request)
        lock.unlock()
        let body: String
        switch request.url?.path {
        case "/v1/start":
            body = #"{"instanceId":"one","state":"running"}"#
        case "/v1/engines":
            body = #"{"instances":[{"instanceId":"one","state":"running"}]}"#
        case "/v1/engines/one/metrics", "/v1/stop":
            body = "{}"
        default:
            body = "{}"
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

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

private final class LoudAliasStarter: AliasStarter, @unchecked Sendable {
    private let lock = NSLock()
    private var outputByteCount = 0
    private var finished = false

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    var recordedOutputByteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return outputByteCount
    }

    func start(alias: Alias, cli: URL, configDirectory: String, daemonURL: URL, environment: [String: String]) async throws -> StartResponse {
        let result = try await ProcessCLIExecutor().execute(executable: cli, arguments: [], environment: environment)
        lock.lock()
        outputByteCount = result.standardOutput.utf8.count + result.standardError.utf8.count
        lock.unlock()
        try await Task.sleep(nanoseconds: 500_000_000)
        lock.lock()
        finished = true
        lock.unlock()
        return StartResponse(instanceId: "loud-instance", state: .running)
    }
}

final class FakeAliasStarter: AliasStarter, @unchecked Sendable {
    private let lock = NSLock()
    private var started: [Alias] = []
    var aliases: [Alias] { started }
    var startError: Error?
    var startDelayNanoseconds: UInt64 = 0
    private var daemonAddresses: [String] = []

    var recordedDaemonURLs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return daemonAddresses
    }

    func start(alias: Alias, cli: URL, configDirectory: String, daemonURL: URL, environment: [String: String]) async throws -> StartResponse {
        lock.lock()
        started.append(alias)
        daemonAddresses.append(daemonURL.absoluteString)
        lock.unlock()
        if startDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: startDelayNanoseconds)
        }
        if let startError { throw startError }
        return StartResponse(instanceId: "new-instance", state: .running)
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

    func testDaemonErrorDetailsDoNotReachLocalizedMenuError() async {
        let client = FakeDaemonClient()
        let secret = "daemon-echoed-layered-secret"
        client.listError = DaemonClientError.httpStatus(500, secret)
        let (controller, _, _, _) = makeController(client: client)
        await controller.refresh().value
        XCTAssertFalse(controller.errorMessage?.contains(secret) == true)
        XCTAssertFalse(controller.menu.items.contains { $0.title.contains(secret) })
        XCTAssertTrue(controller.errorMessage?.contains("HTTP 500") == true)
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

    func testAliasStartTracksInstanceAndSurfacesFailure() async throws {
        let (controller, _, starter, defaults) = makeController()
        defaults.set("/usr/bin/true", forKey: AppSettings.cliPathKey)
        defaults.set("/tmp", forKey: AppSettings.configDirectoryKey)
        let alias = Alias(name: "registered", reference: "/tmp/Spinloop")
        await controller.startAlias(alias).value
        XCTAssertEqual(controller.lastStartedInstanceID, "new-instance")
        XCTAssertEqual(starter.recordedDaemonURLs, ["http://127.0.0.1:4242"])
        XCTAssertTrue(controller.menu.items.contains { $0.title == "Started instance: new-instance" })

        starter.startError = DiscoveryError.cliFailed("start failed")
        await controller.startAlias(alias).value
        XCTAssertNil(controller.lastStartedInstanceID)
        XCTAssertTrue(controller.errorMessage?.contains("start failed") == true)
    }

    func testAliasStartRemainsResponsiveWithLargeProcessOutput() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cli = directory.appendingPathComponent("spinloop-loud")
        let script = "#!/bin/sh\n/bin/dd if=/dev/zero bs=1048576 count=1 2>/dev/null\n/bin/dd if=/dev/zero bs=1048576 count=1 1>&2 2>/dev/null\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        defaults.set(cli.path, forKey: AppSettings.cliPathKey)
        defaults.set(directory.path, forKey: AppSettings.configDirectoryKey)
        let starter = LoudAliasStarter()
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            starter: starter,
            defaults: defaults,
            environment: ["PATH": "/bin:/usr/bin"]
        )
        let task = controller.startAlias(Alias(name: "registered", reference: "/tmp/Spinloop"))
        await Task.yield()
        XCTAssertFalse(starter.isFinished, "the main actor was blocked by process output")
        await task.value
        XCTAssertEqual(starter.recordedOutputByteCount, 2 * 1_048_576)
        XCTAssertEqual(controller.lastStartedInstanceID, "loud-instance")
    }

    func testDotEnvTokenAuthenticatesLongLivedStartListMetricsAndStop() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Spinloop")
        try Data("PROVIDER llamacpp\nMODEL org/model\n".utf8).write(to: source)
        try Data("SPINLOOP_API_TOKEN=controller-dotenv-secret\n".utf8).write(to: directory.appendingPathComponent(".env"))
        let config = try JSONSerialization.data(withJSONObject: ["aliases": ["registered": source.path]])
        try config.write(to: directory.appendingPathComponent("config.json"))
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        defaults.set(directory.path, forKey: AppSettings.configDirectoryKey)
        defaults.set("/usr/bin/true", forKey: AppSettings.cliPathKey)
        let transport = ControllerTransport()
        let controller = MenuBarController(
            starter: DaemonAliasStarter(transport: transport),
            defaults: defaults,
            environment: [:],
            daemonTransport: transport
        )
        controller.reloadAliases()
        let alias = try XCTUnwrap(controller.aliases.first)
        await controller.startAlias(alias).value
        await controller.refresh().value
        await controller.stopInstance("one").value

        let paths = transport.requests.map { $0.url?.path }
        XCTAssertTrue(paths.contains("/v1/start"))
        XCTAssertTrue(paths.contains("/v1/engines"))
        XCTAssertTrue(paths.contains("/v1/engines/one/metrics"))
        XCTAssertTrue(paths.contains("/v1/stop"))
        for request in transport.requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer controller-dotenv-secret")
            if let body = request.httpBody {
                XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("controller-dotenv-secret"))
            }
        }
        XCTAssertNil(controller.errorMessage)
    }
}
