import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

private func allMenuItems(_ menu: NSMenu) -> [NSMenuItem] {
    menu.items.flatMap { item in
        var result = [item]
        if let submenu = item.submenu {
            result.append(contentsOf: allMenuItems(submenu))
        }
        return result
    }
}

private func allMenus(_ menu: NSMenu) -> [NSMenu] {
    var result = [menu]
    for item in menu.items {
        if let submenu = item.submenu {
            result.append(contentsOf: allMenus(submenu))
        }
    }
    return result
}

private func hasAdjacentSeparators(_ menu: NSMenu) -> Bool {
    zip(menu.items, menu.items.dropFirst()).contains { $0.isSeparatorItem && $1.isSeparatorItem }
}

private func isRunningEngineStatusTitle(_ title: String) -> Bool {
    title == "Engines running" ||
        title == "1 engine running" ||
        title.hasSuffix(" engines running")
}

private func isRunningEngineStatusItem(_ item: NSMenuItem) -> Bool {
    isRunningEngineStatusTitle(item.title)
}

private func drainMainQueue() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async {
            continuation.resume()
        }
    }
}

private final class ControllerTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    var pingError: Error?

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(request)
        lock.unlock()
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        record(request)
        let body: String
        switch request.url?.path {
        case "/v1/ping":
            if let pingError { throw pingError }
            body = #"{"status":"ok","version":"1.68.0"}"#
        case "/v1/aliases":
            body = #"{"aliases":[]}"#
        case "/v1/aliases/registered/start", "/v1/start":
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
    private var aliasStarts: [String] = []
    private var logRequestsValue: [String] = []
    private var logOffsetRequestsValue: [(instanceId: String, offset: Int64)] = []
    private var listCountValue = 0
    var instances: [EngineInstance] = []
    var aliases: [Alias] = []
    var pingResponse = PingResponse(status: "ok", version: "1.68.0")
    var pingError: Error?
    var aliasListError: Error?
    var listError: Error?
    var metricsError: Error?
    var metricsResponse = EngineMetrics()
    var metricsHandler: ((String) async throws -> EngineMetrics)?
    var listDelayNanoseconds: UInt64 = 0
    var aliasStartError: Error?
    var aliasStartResponse = AliasStartResponse(instanceId: "new-instance", state: .running)
    var logResponse = LogsResponse(content: "log-output", nextOffset: 9, size: 9)
    var logError: Error?
    var logDelayNanoseconds: UInt64 = 0
    var logHandler: ((String) async throws -> LogsResponse)?
    var logOffsetHandler: ((String, Int64) async throws -> LogsResponse)?
    private var pingCountValue = 0
    var pingDelayNanoseconds: UInt64 = 0
    var pingHandler: (() async throws -> PingResponse)?

    var stopRequests: [StopRequest] {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    var aliasStartNames: [String] {
        lock.lock()
        defer { lock.unlock() }
        return aliasStarts
    }

    var logRequests: [String] {
        lock.lock()
        defer { lock.unlock() }
        return logRequestsValue
    }

    var logOffsetRequests: [(instanceId: String, offset: Int64)] {
        lock.lock()
        defer { lock.unlock() }
        return logOffsetRequestsValue
    }

    var listCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return listCountValue
    }

    var pingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pingCountValue
    }

    private func incrementListCount() {
        lock.lock()
        listCountValue += 1
        lock.unlock()
    }

    private func incrementPingCount() {
        lock.lock()
        pingCountValue += 1
        lock.unlock()
    }

    func listAliases() async throws -> [Alias] {
        if let aliasListError { throw aliasListError }
        return aliases
    }

    func listInstances() async throws -> [EngineInstance] {
        incrementListCount()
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

    func metrics(instanceId: String) async throws -> EngineMetrics {
        if let metricsHandler {
            return try await metricsHandler(instanceId)
        }
        if let metricsError { throw metricsError }
        return metricsResponse
    }

    func logs(instanceId: String) async throws -> LogsResponse {
        recordLogRequest(instanceId)
        return try await performLogRequest(instanceId: instanceId, offset: nil)
    }

    func logs(instanceId: String, offset: Int64) async throws -> LogsResponse {
        recordLogRequest(instanceId, offset: offset)
        return try await performLogRequest(instanceId: instanceId, offset: offset)
    }

    private func performLogRequest(instanceId: String, offset: Int64?) async throws -> LogsResponse {
        if logDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: logDelayNanoseconds)
        }
        if let offset, let logOffsetHandler {
            return try await logOffsetHandler(instanceId, offset)
        }
        if let logHandler {
            return try await logHandler(instanceId)
        }
        if let logError { throw logError }
        return logResponse
    }

    func ping() async throws -> PingResponse {
        incrementPingCount()
        if pingDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: pingDelayNanoseconds)
        }
        if let pingHandler {
            return try await pingHandler()
        }
        if let pingError { throw pingError }
        return pingResponse
    }

    func start(_ request: StartRequest) async throws -> StartResponse {
        StartResponse(instanceId: "new-instance", state: .running)
    }

    func aliasMetadata(alias: String) async throws -> AliasMetadataResponse {
        throw DaemonClientError.invalidResponse("alias metadata is not used by this controller fake")
    }

    private func recordAliasStart(_ alias: String) {
        lock.lock()
        aliasStarts.append(alias)
        lock.unlock()
    }

    private func recordLogRequest(_ instanceId: String, offset: Int64? = nil) {
        lock.lock()
        logRequestsValue.append(instanceId)
        if let offset {
            logOffsetRequestsValue.append((instanceId: instanceId, offset: offset))
        }
        lock.unlock()
    }

    func startAlias(alias: String) async throws -> AliasStartResponse {
        recordAliasStart(alias)
        if let aliasStartError { throw aliasStartError }
        return aliasStartResponse
    }

    private func recordStop(_ request: StopRequest) {
        lock.lock()
        stopped.append(request)
        lock.unlock()
    }

    func stop(_ request: StopRequest) async throws {
        recordStop(request)
    }
}

private final class FakeHarnessTerminalRunner: HarnessTerminalRunning, @unchecked Sendable {
    var scripts: [[String]] = []
    var error: Error?

    func run(script: [String]) throws {
        if let error { throw error }
        scripts.append(script)
    }
}

@MainActor
private final class FakeDaemonProcessController: DaemonProcessControlling, @unchecked Sendable {
    var state: DaemonProcessController.State = .idle
    var processIdentifier: Int32?
    var isDaemonRunning: Bool { state == .running }
    var startConnections: [ResolvedDaemonConnection] = []
    var stopConfirmations: [Bool] = []
    var shutdownCount = 0
    var startError: Error?
    var stopError: Error?

    func start(
        connection: ResolvedDaemonConnection,
        environment: [String: String]
    ) async throws {
        startConnections.append(connection)
        if let startError { throw startError }
        state = .running
        processIdentifier = 4242
    }

    func stop(confirmed: Bool) async throws {
        stopConfirmations.append(confirmed)
        guard confirmed else { throw DaemonProcessError.confirmationRequired }
        if let stopError { throw stopError }
        state = .idle
        processIdentifier = nil
    }

    func shutdown() async throws {
        shutdownCount += 1
        state = .idle
        processIdentifier = nil
    }
}

@MainActor private func testWindowPresentation() -> WindowPresentation {
    WindowPresentation(activate: {}, orderFront: { _ in })
}

@Suite(.serialized)
@MainActor
struct MenuBarControllerTests {
    private func makeController(
        client: FakeDaemonClient = FakeDaemonClient(),
        pollingIntervalNanoseconds: UInt64 = 5_000_000_000,
        logWindowController: LogWindowController? = nil,
        connection: ResolvedDaemonConnection? = nil,
        daemonProcessController: (any DaemonProcessControlling)? = nil,
        daemonTransport: (any HTTPTransport)? = nil,
        aboutWindowController: AboutWindowController? = nil,
        announce: ((String) -> Bool)? = nil,
        harnessTerminalRunner: (any HarnessTerminalRunning)? = nil
    ) -> (MenuBarController, FakeDaemonClient, UserDefaults) {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        let controller = MenuBarController(
            client: client,
            defaults: defaults,
            environment: [:],
            announce: announce ?? { _ in true },
            pollingIntervalNanoseconds: pollingIntervalNanoseconds,
            daemonTransport: daemonTransport,
            logWindowController: logWindowController,
            connection: connection,
            daemonProcessController: daemonProcessController,
            aboutWindowController: aboutWindowController,
            windowPresentation: testWindowPresentation(),
            harnessTerminalRunner: harnessTerminalRunner
        )
        return (controller, client, defaults)
    }

    private func harnessConnection() -> ResolvedDaemonConnection {
        ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/bin/echo",
            socketPath: "/tmp/spinloop-test/daemon.sock",
            endpoint: .unix(socketPath: "/tmp/spinloop-test/daemon.sock")
        )
    }

    @Test func testStartSpinloopActivatesUDSAndStopIsSeparate() async throws {
        let socketPath = "/tmp/spinloop-test/daemon.sock"
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let lifecycle = FakeDaemonProcessController()
        let transport = ControllerTransport()
        let (controller, client, defaults) = makeController(
            connection: connection,
            daemonProcessController: lifecycle,
            daemonTransport: transport
        )

        await controller.startSpinloop().value

        #expect(lifecycle.startConnections.count == 1)
        #expect(controller.connection?.endpoint == connection.endpoint)
        #expect(defaults.string(forKey: AppSettings.daemonURLKey) == "")
        #expect(client.stopRequests.isEmpty)

        await controller.stopSpinloop(confirmed: false).value
        #expect(lifecycle.stopConfirmations == [false])
        #expect(controller.errorMessage?.contains("Confirm") == true)
        await controller.stopSpinloop(confirmed: true).value
        #expect(lifecycle.stopConfirmations == [false, true])
        #expect(lifecycle.state == .idle)
        #expect(client.stopRequests.isEmpty)
    }

    @Test func testStartSpinloopFailureDoesNotActivateUDS() async throws {
        let socketPath = "/tmp/spinloop-test/\(UUID().uuidString)/daemon.sock"
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let lifecycle = FakeDaemonProcessController()
        lifecycle.startError = DaemonProcessError.startupFailed
        let (controller, client, defaults) = makeController(
            connection: connection,
            daemonProcessController: lifecycle
        )

        await controller.startSpinloop().value

        #expect(lifecycle.startConnections.count == 1)
        #expect(lifecycle.state == .idle)
        #expect(controller.isDaemonConnected == false)
        #expect(defaults.object(forKey: AppSettings.daemonURLKey) == nil)
        #expect(controller.errorMessage?.contains("The daemon did not start") == true)
        #expect(client.pingCount == 0)
    }

    @Test func testDaemonLifecycleMenuState() async throws {
        let socketPath = "/tmp/spinloop-test/daemon.sock"
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let lifecycle = FakeDaemonProcessController()
        let (controller, _, _) = makeController(
            connection: connection,
            daemonProcessController: lifecycle
        )
        await controller.refresh().value
        let start = try #require(allMenuItems(controller.menu).first { $0.title == "Start Spinloop" })
        #expect(start.isEnabled)
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Stop Spinloop" })

        lifecycle.state = .running
        await controller.refresh().value
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Start Spinloop" })
        let runningStop = try #require(allMenuItems(controller.menu).first { $0.title == "Stop Spinloop" })
        #expect(runningStop.isEnabled)
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Daemon: running" })

        lifecycle.state = .stopping
        await controller.refresh().value
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Start Spinloop" })
        let stoppingStop = try #require(allMenuItems(controller.menu).first { $0.title == "Stop Spinloop" })
        #expect(!stoppingStop.isEnabled)
        #expect(allMenuItems(controller.menu).contains { $0.title == "Daemon: stopping" })

        lifecycle.state = .starting
        await controller.refresh().value
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Start Spinloop" })
        let startingStop = try #require(allMenuItems(controller.menu).first { $0.title == "Stop Spinloop" })
        #expect(startingStop.isEnabled)
    }

    @Test func testStopSpinloopShowsConfirmationWithRunningEngines() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let lifecycle = FakeDaemonProcessController()
        lifecycle.state = .running
        let (controller, _, _) = makeController(
            client: client,
            connection: harnessConnection(),
            daemonProcessController: lifecycle
        )
        await controller.refresh().value
        var presentedAlert: NSAlert?
        controller.runAlert = { alert in
            presentedAlert = alert
            return .alertFirstButtonReturn
        }
        let stop = try #require(controller.menu.items.first { $0.title == "Stop Spinloop" })
        let action = try #require(stop.action)

        #expect(NSApplication.shared.sendAction(action, to: stop.target, from: stop))

        let alert = try #require(presentedAlert)
        #expect(alert.messageText == "Stop Spinloop daemon?")
        #expect(alert.informativeText.contains("engines"))
        #expect(lifecycle.stopConfirmations.isEmpty)
        #expect(lifecycle.state == .running)
    }

    @Test func testQuitWithRunningEnginesRequiresConfirmation() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        var alerts: [NSAlert] = []
        var terminationCount = 0
        controller.terminateApplication = { terminationCount += 1 }
        controller.runAlert = { alert in
            alerts.append(alert)
            return .alertFirstButtonReturn
        }
        let quit = try #require(controller.menu.items.first { $0.title == "Quit Spinloop Desktop" })
        let action = try #require(quit.action)

        #expect(NSApplication.shared.sendAction(action, to: quit.target, from: quit))

        #expect(terminationCount == 0)
        #expect(alerts.count == 1)
        #expect(alerts[0].messageText == "Quit Spinloop Desktop?")
        #expect(alerts[0].informativeText == "1 engine is running. Quit anyway?")

        client.instances.append(EngineInstance(instanceId: "two", state: .running))
        await controller.refresh().value
        controller.runAlert = { alert in
            alerts.append(alert)
            return .alertSecondButtonReturn
        }
        controller.quit()

        #expect(terminationCount == 1)
        #expect(alerts.count == 2)
        #expect(alerts[1].informativeText == "2 engines are running. Quit anyway?")
    }

    @Test func testQuitWithoutRunningEnginesSkipsAdditionalConfirmation() async {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .stopped)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        var alertCount = 0
        var terminationCount = 0
        controller.runAlert = { _ in
            alertCount += 1
            return .alertSecondButtonReturn
        }
        controller.terminateApplication = { terminationCount += 1 }

        controller.quit()

        #expect(alertCount == 0)
        #expect(terminationCount == 1)
    }

    @Test func testLaunchStartsOwnedDaemonWhenUDSSocketIsAbsent() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let socketPath = directory.appendingPathComponent("daemon.sock").path
        let connection = ResolvedDaemonConnection(
            configurationDirectory: directory.path,
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let lifecycle = FakeDaemonProcessController()
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            connection: connection,
            daemonProcessController: lifecycle
        )
        defer { controller.stopPolling() }

        await controller.start().value
        await controller.refresh().value

        #expect(lifecycle.startConnections.count == 1)
        #expect(lifecycle.state == .running)
        #expect(controller.isDaemonConnected)
        #expect(transport.requests.map { $0.url?.path }.contains { $0 == "/v1/ping" })
    }

    @Test func testLaunchUsesExistingUDSWithoutTakingOwnership() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let socketPath = directory.appendingPathComponent("daemon.sock").path
        #expect(FileManager.default.createFile(atPath: socketPath, contents: Data("existing".utf8)))
        let connection = ResolvedDaemonConnection(
            configurationDirectory: directory.path,
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let lifecycle = FakeDaemonProcessController()
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            connection: connection,
            daemonProcessController: lifecycle
        )
        defer { controller.stopPolling() }

        await controller.start().value
        await controller.refresh().value

        #expect(lifecycle.startConnections.isEmpty)
        #expect(controller.isDaemonConnected)
        #expect(controller.connection?.endpoint == connection.endpoint)
    }

    @Test func testExplicitHTTPURLsDisableLocalLifecycleWithoutFallback() async throws {
        for address in ["https://daemon.example.com", "http://127.0.0.1:4242"] {
            let socketPath = "/tmp/spinloop-test/\(UUID().uuidString)/daemon.sock"
            let connection = ResolvedDaemonConnection(
                configurationDirectory: "/tmp/spinloop-test",
                cliPath: "/bin/echo",
                socketPath: socketPath,
                endpoint: .http(baseURL: URL(string: address)!)
            )
            let lifecycle = FakeDaemonProcessController()
            let transport = ControllerTransport()
            let controller = MenuBarController(
                defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
                environment: [:],
                announce: { _ in true },
                daemonTransport: transport,
                connection: connection,
                daemonProcessController: lifecycle
            )
            await controller.start().value
            await controller.refresh().value

            let start = try #require(allMenuItems(controller.menu).first { $0.title == "Start Spinloop" })
            let stop = try #require(allMenuItems(controller.menu).first { $0.title == "Stop Spinloop" })
            #expect(!start.isEnabled)
            #expect(!stop.isEnabled)
            await controller.startSpinloop().value
            await controller.stopSpinloop(confirmed: true).value
            #expect(lifecycle.startConnections.isEmpty)
            #expect(lifecycle.stopConfirmations.isEmpty)
            controller.stopPolling()
        }
    }

    @Test func testUnavailableExistingSocketIsQuietAndDoesNotRequestData() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let socketPath = directory.appendingPathComponent("daemon.sock").path
        #expect(FileManager.default.createFile(atPath: socketPath, contents: Data("stale".utf8)))
        let connection = ResolvedDaemonConnection(
            configurationDirectory: directory.path,
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let lifecycle = FakeDaemonProcessController()
        let transport = ControllerTransport()
        transport.pingError = DaemonClientError.transportFailure
        let controller = MenuBarController(
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            connection: connection,
            daemonProcessController: lifecycle
        )
        defer { controller.stopPolling() }

        await controller.start().value
        await controller.refresh().value

        #expect(lifecycle.startConnections.isEmpty)
        #expect(controller.errorMessage == nil)
        #expect(allMenuItems(controller.menu).contains { $0.title == "Not connected to a daemon" })
        #expect(transport.requests.contains { $0.url?.path == "/v1/ping" })
        #expect(transport.requests.allSatisfy { $0.url?.path == "/v1/ping" })
    }

    @Test func testShutdownDoesNotSignalExternalDaemonAndStopsOwnedChild() async throws {
        let lifecycle = FakeDaemonProcessController()
        let transport = ControllerTransport()
        let remoteConnection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/bin/echo",
            socketPath: "/tmp/spinloop-test/daemon.sock",
            endpoint: .http(baseURL: URL(string: "https://daemon.example.com")!)
        )
        let remoteController = MenuBarController(
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            connection: remoteConnection,
            daemonProcessController: lifecycle
        )
        try await remoteController.shutdown()
        #expect(lifecycle.shutdownCount == 0)

        let socketPath = "/tmp/spinloop-test/daemon.sock"
        let localConnection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/bin/echo",
            socketPath: socketPath,
            endpoint: .unix(socketPath: socketPath)
        )
        let localController = MenuBarController(
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            connection: localConnection,
            daemonProcessController: lifecycle
        )
        try await localController.shutdown()
        #expect(lifecycle.shutdownCount == 0)

        lifecycle.state = .running
        try await localController.shutdown()
        #expect(lifecycle.shutdownCount == 1)
        #expect(lifecycle.state == .idle)
    }

    @Test func testSettingsWindowAppliesConnectionAndReplacesConfigPanel() async throws {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: defaults,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { _ in true },
            daemonTransport: transport,
            settingsWindowOpener: { _ in },
            windowPresentation: testWindowPresentation()
        )
        await controller.refresh().value
        let settingsItem = try #require(allMenuItems(controller.menu).first { $0.title == "Settings…" })
        #expect(settingsItem.keyEquivalent == ",")
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Choose Config Directory…" })
        let settings = try #require(controller.settingsWindowController)
        settings.show()
        settings.cliPathField?.stringValue = "/bin/echo"
        settings.configurationDirectoryField?.stringValue = "/tmp/config"
        settings.socketPathField?.stringValue = "/tmp/custom-daemon.sock"
        settings.daemonURLField?.stringValue = ""

        #expect(settings.save())
        #expect(controller.connection?.socketPath == "/tmp/custom-daemon.sock")
        #expect(controller.connection?.endpoint == .unix(socketPath: "/tmp/custom-daemon.sock"))
        #expect(defaults.string(forKey: AppSettings.socketPathKey) == "/tmp/custom-daemon.sock")
    }

    @Test func testApplyConnectionUpdatesAboutClient() async throws {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: defaults,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            windowPresentation: testWindowPresentation()
        )
        let about = try #require(controller.aboutWindowController)
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/config",
            cliPath: nil,
            socketPath: "/tmp/daemon.sock",
            endpoint: .http(baseURL: URL(string: "http://127.0.0.1:4242")!)
        )

        try controller.applyConnection(connection)
        await about.show().value

        #expect(about.daemonVersion == "1.68.0")
        #expect(transport.requests.contains { $0.url?.path == "/v1/ping" })
    }

    @Test func testStopAllWithoutConfirmationSendsNothing() async {
        let (controller, client, _) = makeController()
        await controller.refresh().value
        await controller.stopAll(confirmed: false).value
        #expect(client.stopRequests.isEmpty)
        #expect(controller.errorMessage?.contains("confirmation") == true)
    }

    @Test func testConfirmedStopAllAndInstanceStopAreExplicit() async throws {
        let (controller, client, _) = makeController()
        await controller.refresh().value
        await controller.stopAll(confirmed: true).value
        await controller.stopInstance("instance-1").value
        await controller.stopInstance(" ").value
        #expect(client.stopRequests.count == 2)
        #expect(client.stopRequests[0].all == true)
        #expect(client.stopRequests[1].instanceId == "instance-1")
    }

    @Test func testPollingRefreshesPeriodically() async {
        let client = FakeDaemonClient()
        let (controller, _, _) = makeController(client: client, pollingIntervalNanoseconds: 1_000_000)
        controller.start()
        defer { controller.stopPolling() }
        try? await Task.sleep(nanoseconds: 200_000_000)
        controller.stopPolling()
        #expect(client.listCount >= 2)
    }

    @Test func testStoppingPollingCancelsInflightRefresh() async {
        let client = FakeDaemonClient()
        client.listDelayNanoseconds = 500_000_000
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        let task = controller.refresh()
        controller.stopPolling()
        await task.value

        #expect(!controller.isDaemonConnected)
        #expect(controller.instances.isEmpty)
    }

    @Test func testNewerRefreshCancelsSupersededSnapshot() async {
        let client = FakeDaemonClient()
        client.listDelayNanoseconds = 200_000_000
        client.instances = [EngineInstance(instanceId: "old", state: .running)]
        let (controller, _, _) = makeController(client: client)
        let first = controller.refresh()
        client.instances = [EngineInstance(instanceId: "new", state: .running)]
        let second = controller.refresh()
        await first.value
        await second.value
        #expect(controller.instances.compactMap(\.instanceId) == ["new"])
    }

    @Test func testRefreshMarksPreviousInstancesStaleOnFailure() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        #expect(!controller.stale)
        #expect(allMenuItems(controller.menu).contains { $0.title == "Identity: Unavailable" })
        client.metricsError = DaemonClientError.httpStatus(500, "unavailable")
        await controller.refresh().value
        #expect(controller.isDaemonConnected)
        #expect(controller.stale)
        #expect(controller.instances.count == 1)
        #expect(allMenuItems(controller.menu).contains { $0.title == "Stale data — last refresh failed" })
    }

    @Test func testDaemonErrorDetailsDoNotReachLocalizedMenuError() async {
        let client = FakeDaemonClient()
        let secret = "daemon-echoed-layered-secret"
        client.listError = DaemonClientError.httpStatus(500, secret)
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        #expect(controller.errorMessage?.contains(secret) != true)
        #expect(!allMenuItems(controller.menu).contains { $0.title.contains(secret) })
        #expect(controller.errorMessage?.contains("HTTP 500") == true)
    }

    @Test func testRemoteHTTPURLProducesActionableMenuWarning() async {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        defaults.set("http://daemon.example.com:4242", forKey: AppSettings.daemonURLKey)
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: defaults,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport
        )

        await controller.refresh().value

        #expect(controller.errorMessage?.contains("HTTPS") == true)
        #expect(controller.errorMessage?.contains("daemon.example.com") != true)
        #expect(transport.requests.isEmpty)
    }

    @Test func testInvalidConnectionBlocksAllDaemonActions() async {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        defaults.set("http://daemon.example.com:4242", forKey: AppSettings.daemonURLKey)
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: defaults,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport
        )

        await controller.refresh().value
        await controller.stopAll(confirmed: true).value
        await controller.stopInstance("one").value
        await controller.startAlias(Alias(name: "registered", reference: "/tmp/Spinloop")).value
        await controller.showLogs("one").value

        #expect(transport.requests.isEmpty)
        #expect(controller.errorMessage?.contains("HTTPS") == true)
    }

    @Test func testAboutMenuItemOpensWindow() async throws {
        let client = FakeDaemonClient()
        client.pingResponse = PingResponse(status: "ok", version: "2.0.0")
        let about = AboutWindowController(
            client: client,
            versionProvider: { "dev" },
            openWindow: { _ in },
            openURL: { _ in }
        )
        let (controller, _, _) = makeController(client: client, aboutWindowController: about)
        await controller.refresh().value
        let item = try #require(controller.menu.items.first { $0.title == "About…" })
        let action = try #require(item.action)
        let pingCountBeforeAbout = client.pingCount

        NSApplication.shared.sendAction(action, to: item.target, from: item)
        for _ in 0..<20 {
            if about.daemonVersion == "2.0.0" { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(about.window != nil)
        #expect(about.desktopVersion == "dev")
        #expect(about.daemonVersion == "2.0.0")
        #expect(client.pingCount == pingCountBeforeAbout + 1)
    }

    @Test func testAboutOpensWithoutPingingInvalidFallbackConnection() async throws {
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        defaults.set("http://daemon.example.com:4242", forKey: AppSettings.daemonURLKey)
        let transport = ControllerTransport()
        let controller = MenuBarController(
            defaults: defaults,
            environment: [:],
            announce: { _ in true },
            daemonTransport: transport,
            windowPresentation: testWindowPresentation()
        )

        await controller.showAbout().value

        let about = try #require(controller.aboutWindowController)
        #expect(transport.requests.isEmpty)
        #expect(about.window != nil)
        #expect(!about.desktopVersion.isEmpty)
        #expect(about.desktopVersionField?.stringValue == about.desktopVersion)
        #expect(about.daemonVersion == MenuPresentation.unavailable)
        #expect(about.daemonVersionField?.stringValue == MenuPresentation.unavailable)
        #expect(about.websiteButton != nil)
    }

    @Test func testViewLogsControlsCoverEveryInstanceState() async {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "running", state: .running),
            EngineInstance(instanceId: "stopped", state: .stopped),
            EngineInstance(instanceId: "crashed", state: .crashed)
        ]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        for id in ["running", "stopped", "crashed"] {
            let item = allMenuItems(controller.menu).first {
                $0.title == "View Logs…" && ($0.representedObject as? String) == id
            }
            #expect(item?.isEnabled == true)
        }
    }

    @Test func testMissingInstanceIDDoesNotEnableLogControl() async {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: nil, state: .crashed)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        #expect(!allMenuItems(controller.menu).contains { $0.title == "View Logs…" })
    }

    @Test func testViewLogsMenuItemOpensWindow() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "engine-1", state: .crashed)]
        client.logResponse = LogsResponse(content: "crash-output", nextOffset: 12, size: 12)
        let logController = LogWindowController(client: client, openWindow: { _ in })
        let (controller, _, _) = makeController(client: client, logWindowController: logController)
        await controller.refresh().value
        let item = try #require(allMenuItems(controller.menu).first {
            $0.title == "View Logs…" && ($0.representedObject as? String) == "engine-1"
        })
        let action = try #require(item.action)

        NSApplication.shared.sendAction(action, to: item.target, from: item)
        for _ in 0..<20 {
            if logController.logText == "crash-output" { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(logController.currentInstanceID == "engine-1")
        #expect(logController.logText == "crash-output")
        #expect(client.logRequests == ["engine-1"])
    }

    @Test func testMenuPlacesDaemonSectionAboveQuitWhenNoEnginesRun() async throws {
        let lifecycle = FakeDaemonProcessController()
        lifecycle.state = .running
        let (controller, _, _) = makeController(
            connection: harnessConnection(),
            daemonProcessController: lifecycle
        )
        await controller.refresh().value

        let items = controller.menu.items
        #expect(items.count == 11)
        #expect(items[0].title == "Show Metrics")
        #expect(items[0].isEnabled == true)
        #expect(items[1].isSeparatorItem)
        #expect(items[2].title == "Engines (0 running)")
        #expect(items[3].title == "Aliases")
        #expect(items[4].isSeparatorItem)
        #expect(items[5].title == "Settings…")
        #expect(items[6].title == "About…")
        #expect(items[7].isSeparatorItem)
        #expect(items[8].title == "Stop Spinloop")
        #expect(items[9].isSeparatorItem)
        #expect(items[10].title == "Quit Spinloop Desktop")

        let titles = items.map(\.title)
        #expect(titles.filter { $0 == "Show Metrics" }.count == 1)
        #expect(!titles.contains(where: isRunningEngineStatusTitle))
        #expect(!titles.contains("Daemon: running"))
        #expect(allMenus(controller.menu).allSatisfy { !hasAdjacentSeparators($0) })
    }

    @Test func testMenuPlacesDaemonStatusAboveQuitWhenDisconnected() async throws {
        let client = FakeDaemonClient()
        client.pingError = DaemonClientError.transportFailure
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        await controller.refresh().value

        let items = controller.menu.items
        #expect(items.count == 10)
        #expect(items[0].title == "Show Metrics")
        #expect(items[0].isEnabled == true)
        #expect(items[1].isSeparatorItem)
        #expect(items[2].title == "Settings…")
        #expect(items[3].title == "About…")
        #expect(items[4].isSeparatorItem)
        #expect(items[5].title == "Start Spinloop")
        #expect(items[6].title == "Daemon request failed; check the daemon connection.")
        #expect(items[7].title == "Not connected to a daemon")
        #expect(items[8].isSeparatorItem)
        #expect(items[9].title == "Quit Spinloop Desktop")
        #expect(items.map(\.title).filter { $0 == "Show Metrics" }.count == 1)
        #expect(!items.contains(where: isRunningEngineStatusItem))
        #expect(allMenus(controller.menu).allSatisfy { !hasAdjacentSeparators($0) })
    }

    @Test func testRunningEngineStatusIsGreenAndImmediatelyAboveShowMetrics() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "running-one", state: .running),
            EngineInstance(instanceId: "running-two", state: .running),
            EngineInstance(instanceId: "stopped", state: .stopped)
        ]
        let lifecycle = FakeDaemonProcessController()
        lifecycle.state = .running
        let (controller, _, _) = makeController(
            client: client,
            connection: harnessConnection(),
            daemonProcessController: lifecycle
        )
        await controller.refresh().value

        let items = controller.menu.items
        let status = try #require(items.first(where: isRunningEngineStatusItem))
        #expect(items.count == 12)
        #expect(items[0] === status)
        #expect(status.title == "2 engines running")
        #expect(!status.isEnabled)
        #expect(items[1].title == "Show Metrics")
        #expect(items[1].isEnabled)
        #expect(items[2].isSeparatorItem)
        #expect(items[3].title == "Engines (2 running)")
        #expect(items[4].title == "Aliases")
        #expect(items[5].isSeparatorItem)
        #expect(items[6].title == "Settings…")
        #expect(items[7].title == "About…")
        #expect(items[8].isSeparatorItem)
        #expect(items[9].title == "Stop Spinloop")
        #expect(items[10].isSeparatorItem)
        #expect(items[11].title == "Quit Spinloop Desktop")
        #expect(items.filter(isRunningEngineStatusItem).count == 1)
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Daemon: running" })
        #expect(allMenus(controller.menu).allSatisfy { !hasAdjacentSeparators($0) })

        let image = try #require(status.image)
        #expect(image.accessibilityDescription == "2 engines running")
        #expect(!image.isTemplate)
        if status.responds(to: NSSelectorFromString("preferredImageVisibility")) {
            let visibility = status.value(forKey: "preferredImageVisibility") as? NSNumber
            #expect(visibility?.intValue == 1)
        }
        let rendered = NSImage(size: NSSize(width: 24, height: 24))
        rendered.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: rendered.size))
        rendered.unlockFocus()
        let data = try #require(rendered.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        let actual = try #require(bitmap.colorAt(
            x: bitmap.pixelsWide / 2,
            y: bitmap.pixelsHigh / 2
        ))
        let expectedImage = NSImage(size: rendered.size)
        expectedImage.lockFocus()
        NSColor.systemGreen.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: expectedImage.size)).fill()
        expectedImage.unlockFocus()
        let expectedData = try #require(expectedImage.tiffRepresentation)
        let expectedBitmap = try #require(NSBitmapImageRep(data: expectedData))
        let expected = try #require(expectedBitmap.colorAt(
            x: expectedBitmap.pixelsWide / 2,
            y: expectedBitmap.pixelsHigh / 2
        ))
        #expect(abs(actual.redComponent - expected.redComponent) < 0.01)
        #expect(abs(actual.greenComponent - expected.greenComponent) < 0.01)
        #expect(abs(actual.blueComponent - expected.blueComponent) < 0.01)
        #expect(actual.alphaComponent == 1)
    }

    @Test func testRunningEngineStatusAppearsAndDisappearsWithEngineState() async {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .stopped)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        #expect(controller.menu.items[0].title == "Show Metrics")
        #expect(!controller.menu.items.contains(where: isRunningEngineStatusItem))

        client.instances[0].state = .running
        await controller.refresh().value
        #expect(controller.menu.items[0].title == "1 engine running")
        #expect(controller.menu.items[1].title == "Show Metrics")

        client.instances.append(EngineInstance(instanceId: "two", state: .running))
        await controller.refresh().value
        #expect(controller.menu.items[0].title == "2 engines running")
        #expect(controller.menu.items[1].title == "Show Metrics")

        for index in client.instances.indices {
            client.instances[index].state = .stopped
        }
        await controller.refresh().value
        #expect(controller.menu.items[0].title == "Show Metrics")
        #expect(!controller.menu.items.contains(where: isRunningEngineStatusItem))
    }

    @Test func testRunningEngineStatusDisappearsWhenDaemonDisconnects() async {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        #expect(controller.menu.items[0].title == "1 engine running")

        client.pingError = DaemonClientError.transportFailure
        await controller.refresh().value
        #expect(controller.menu.items[0].title == "Show Metrics")
        #expect(!controller.menu.items.contains(where: isRunningEngineStatusItem))
    }

    @Test func testEngineSectionsOfferNoDetailsItem() async {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "running", state: .running),
            EngineInstance(instanceId: "stopped", state: .stopped),
            EngineInstance(instanceId: "crashed", state: .crashed)
        ]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        #expect(!allMenuItems(controller.menu).contains { $0.title == "Details…" })
    }

    @Test func testShowMetricsOpensWindowWithMachineAndEngineSections() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "engine-1", state: .running, runner: "llamacpp", model: "qwen3", uptimeSeconds: 123)
        ]
        client.metricsResponse = EngineMetrics(
            runner: "llamacpp",
            modelId: "qwen3",
            tokens: TokenStats(running: 2),
            cpu: CpuStat(utilization: 28),
            memory: MemoryStat(total: 100, used: 51),
            speed: 12.5,
            promptProgress: 40,
            promptEtaSeconds: 60
        )
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let item = try #require(controller.menu.items.first { $0.title == "Show Metrics" })
        let action = try #require(item.action)

        NSApplication.shared.sendAction(action, to: item.target, from: item)

        let metrics = try #require(controller.metricsWindowController)
        #expect(metrics.window?.title == "Metrics")
        let machine = try #require(metrics.sections.first { $0.kind == .machine })
        #expect(machine.chartViews.map(\.row.label) == ["CPU", "Memory"])
        let engine = try #require(metrics.sections.first { $0.kind == .engine })
        #expect(engine.heading.stringValue == "engine-1 — running")
        #expect(engine.identity?.stringValue == "Identity: qwen3 · llamacpp")
        #expect(engine.uptime?.stringValue == "Uptime: 2m 03s")
        #expect(engine.chartViews.map(\.row.label) == ["Speed", "Prompt"])
        #expect(engine.metricLineLabels.map(\.stringValue) == ["ETA: 1m 00s", "Requests in flight: 2"])
        #expect(engine.logsButton?.isEnabled == true)
    }

    @Test func testMetricsWindowUpdatesFromLaterPolls() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "engine-1", state: .running)]
        client.metricsResponse = EngineMetrics(speed: 10, promptEtaSeconds: 60)
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        controller.showMetrics()

        client.metricsResponse = EngineMetrics(speed: 20, promptEtaSeconds: 120)
        await controller.refresh().value

        let engine = try #require(controller.metricsWindowController?.sections.first { $0.kind == .engine })
        #expect(engine.chartViews.first?.row.current == 20)
        #expect(engine.metricLineLabels.first?.stringValue == "ETA: 2m 00s")
    }

    @Test func testMetricsWindowShowsNotConnectedWhenDaemonDisconnects() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "engine-1", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        controller.showMetrics()

        client.pingError = DaemonClientError.transportFailure
        await controller.refresh().value

        let metrics = try #require(controller.metricsWindowController)
        #expect(metrics.window?.title == "Metrics")
        #expect(metrics.messageLabel?.isHidden == false)
        #expect(metrics.messageLabel?.stringValue == MetricsWindowController.notConnectedMessage)
        #expect(metrics.sections.isEmpty)
    }

    @Test func testMetricsWindowRestoresAfterReconnection() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "engine-1", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        controller.showMetrics()

        client.pingError = DaemonClientError.transportFailure
        await controller.refresh().value
        client.pingError = nil
        await controller.refresh().value

        let metrics = try #require(controller.metricsWindowController)
        #expect(metrics.messageLabel?.isHidden == true)
        #expect(metrics.sections.first?.kind == .engine)
        #expect(metrics.sections.first?.heading.stringValue == "engine-1 — running")
        #expect(metrics.sections.first?.logsButton?.isEnabled == true)
    }

    @Test func testMetricsWindowFollowsRunningEngineSet() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "engine-1", state: .running),
            EngineInstance(instanceId: "engine-2", state: .stopped)
        ]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        controller.showMetrics()

        #expect(controller.metricsWindowController?.sections.compactMap { section in
            section.kind == .engine ? section.heading.stringValue : nil
        } == ["engine-1 — running"])

        client.instances[0].state = .stopped
        await controller.refresh().value

        let metrics = try #require(controller.metricsWindowController)
        #expect(metrics.sections.allSatisfy { $0.kind != .engine })
        #expect(metrics.messageLabel?.isHidden == false)
        #expect(metrics.messageLabel?.stringValue == MetricsWindowController.noRunningEnginesMessage)

        client.instances[0].state = .running
        await controller.refresh().value

        #expect(metrics.sections.contains { $0.kind == .engine && $0.heading.stringValue == "engine-1 — running" })
    }

    @Test func testMetricsWindowLogsButtonOpensLogsForEngine() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "engine-1", state: .running)]
        client.logResponse = LogsResponse(content: "crash-output", nextOffset: 12, size: 12)
        let logController = LogWindowController(client: client, openWindow: { _ in })
        let (controller, _, _) = makeController(client: client, logWindowController: logController)
        await controller.refresh().value
        controller.showMetrics()

        let button = try #require(controller.metricsWindowController?.sections.compactMap(\.logsButton).first)
        let action = try #require(button.action)
        NSApplication.shared.sendAction(action, to: button.target, from: button)
        for _ in 0..<20 {
            if logController.logText == "crash-output" { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(logController.currentInstanceID == "engine-1")
        #expect(logController.logText == "crash-output")
        #expect(client.logRequests == ["engine-1"])
    }

    @Test func testMissingInstanceIDDoesNotEnableStop() async {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: nil, state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        #expect(!allMenuItems(controller.menu).contains { $0.title.hasPrefix("Stop ") && $0.title != "Stop All Engines…" && $0.title != "Stop Spinloop" })
        #expect(allMenuItems(controller.menu).contains { $0.title.hasPrefix("Unavailable") })
    }

    @Test func testDaemonAliasesBecomeMenuControlsWithoutLocalConfig() async throws {
        let client = FakeDaemonClient()
        client.aliases = [Alias(name: "zeta"), Alias(name: "alpha"), Alias(name: "broken", status: "missing")]
        let (controller, _, defaults) = makeController(client: client)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(#"{"aliases":{"local-only":"/tmp/local"}}"#.utf8).write(to: directory.appendingPathComponent("config.json"))
        defaults.set(directory.path, forKey: AppSettings.configDirectoryKey)
        await controller.refresh().value

        #expect(controller.aliases.map(\.name) == ["zeta", "alpha", "broken"])
        #expect(allMenuItems(controller.menu).contains { $0.title == "Start zeta" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Start alpha" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "broken — unavailable" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Start broken" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Start local-only" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Choose Spinloop CLI…" })
    }

    @Test func testEmptyAliasStateIsRendered() async {
        let client = FakeDaemonClient()
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        #expect(controller.aliases.isEmpty)
        #expect(allMenuItems(controller.menu).contains { $0.title == "No registered aliases" })
    }

    @Test func testDisconnectedMenuHidesDaemonActionsAndRecovers() async throws {
        let client = FakeDaemonClient()
        client.pingError = DaemonClientError.transportFailure
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.aliases = [Alias(name: "registered")]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        #expect(!controller.isDaemonConnected)
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Aliases" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Stop All Engines…" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Start registered" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "View Logs…" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Not connected to a daemon" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Settings…" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Quit Spinloop Desktop" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Start Spinloop" })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Stop Spinloop" })
        #expect(allMenuItems(controller.menu).first { $0.title == "Reload Aliases" } == nil)
        #expect(!allMenuItems(controller.menu).contains { $0.title.hasPrefix("Engines (") })
        #expect(!allMenuItems(controller.menu).contains { $0.title == "Aliases" })

        client.pingError = nil
        await controller.refresh().value
        #expect(controller.isDaemonConnected)
        #expect(controller.daemonVersion == "1.68.0")
        #expect(allMenuItems(controller.menu).contains { $0.title == "Start registered" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Stop All Engines…" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "View Logs…" })
        let enginesItem = try #require(controller.menu.items.first { $0.title == "Engines (1 running)" })
        let aliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        #expect(enginesItem.submenu?.items.contains { $0.title == "Stop All Engines…" } == true)
        #expect(aliasesItem.submenu?.items.contains { $0.title == "Reload Aliases" } == true)
        #expect(!controller.menu.items.contains { $0.title == "Stop All Engines…" })
        #expect(!controller.menu.items.contains { $0.title == "Reload Aliases" })
    }

    @Test func testDisconnectedActionsDoNotSendDaemonRequests() async {
        let client = FakeDaemonClient()
        client.pingError = DaemonClientError.transportFailure
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.aliases = [Alias(name: "registered")]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        await controller.startAlias(Alias(name: "registered")).value
        await controller.stopAll(confirmed: true).value
        await controller.stopInstance("one").value
        await controller.showLogs("one").value

        #expect(client.listCount == 0)
        #expect(client.aliasStartNames.isEmpty)
        #expect(client.stopRequests.isEmpty)
        #expect(client.logRequests.isEmpty)
        #expect(controller.errorMessage == nil)
    }

    @Test func testPollWithUnchangedPresentationRetainsMenuAndSubmenuInstances() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.aliases = [Alias(name: "registered")]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        let originalItems = controller.menu.items
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)
        let originalAliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        let originalAliasesMenu = try #require(originalAliasesItem.submenu)

        await controller.refresh().value

        // This field is not rendered by the menu and must not cause a redraw.
        client.metricsResponse = EngineMetrics(lastActiveAt: "later")
        await controller.refresh().value

        #expect(controller.menu.items.count == originalItems.count)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(controller.menu.items.first { $0.title.hasPrefix("Engines (") } === originalEnginesItem)
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        #expect(controller.menu.items.first { $0.title == "Aliases" } === originalAliasesItem)
        #expect(originalAliasesItem.submenu === originalAliasesMenu)
    }

    @Test func testChangedMetricsUpdateOpenSubmenuInPlace() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(
            modelId: "old-model",
            uptimeSeconds: 1,
            tokens: TokenStats(running: 1, generationTokens: 10),
            gpus: [GpuStat(index: 0, utilization: 10, memoryUsed: 1, memoryTotal: 10)],
            cpu: CpuStat(utilization: 10),
            memory: MemoryStat(total: 100, used: 10),
            speed: 5,
            promptProgress: 10,
            promptEtaSeconds: 60
        )
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalItems = controller.menu.items
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)
        let originalSubmenuItems = originalEnginesMenu.items
        let originalChartViews = originalEnginesMenu.items.compactMap { $0.view as? MetricChartView }

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.metricsResponse = EngineMetrics(
            modelId: "new-model",
            uptimeSeconds: 2,
            tokens: TokenStats(running: 3, generationTokens: 30),
            gpus: [GpuStat(index: 0, utilization: 90, memoryUsed: 9, memoryTotal: 10)],
            cpu: CpuStat(utilization: 90),
            memory: MemoryStat(total: 100, used: 90),
            speed: 10,
            promptProgress: 90,
            promptEtaSeconds: 30
        )
        await controller.refresh().value

        #expect(controller.menu.items.count == originalItems.count)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        #expect(originalEnginesMenu.items.count == originalSubmenuItems.count)
        for (current, original) in zip(originalEnginesMenu.items, originalSubmenuItems) {
            #expect(current === original)
        }
        let titles = originalEnginesMenu.items.map(\.title)
        #expect(titles.contains("Identity: new-model"))
        #expect(titles.contains("Uptime: 2s"))
        #expect(titles.contains("ETA: 30s"))
        #expect(titles.contains("Requests in flight: 3"))
        #expect(titles.contains("Generation tokens: 30"))

        let updatedChartViews = originalEnginesMenu.items.compactMap { $0.view as? MetricChartView }
        #expect(updatedChartViews.count == originalChartViews.count)
        for originalView in originalChartViews {
            let updatedView = try #require(updatedChartViews.first { $0.row.label == originalView.row.label })
            #expect(updatedView === originalView)
        }
        #expect(updatedChartViews.contains {
            $0.row.label == "CPU" &&
                $0.row.current == 90 &&
                $0.toolTip == $0.accessibilitySummary &&
                $0.toolTip?.contains("CPU: 90%") == true
        })
        #expect(updatedChartViews.contains { $0.row.label == "Memory" && $0.row.current == 90 })
        #expect(updatedChartViews.contains { $0.row.label == "GPU 0" && $0.row.current == 90 })
        #expect(updatedChartViews.contains { $0.row.label == "GPU 0 memory" && $0.row.current == 90 })
        #expect(updatedChartViews.contains { $0.row.label == "Speed" && $0.row.current == 10 })
        #expect(updatedChartViews.contains { $0.row.label == "Prompt" && $0.row.current == 90 })

        controller.menuDidClose(originalEnginesMenu)
        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        #expect(controller.menu.items.first { $0.title.hasPrefix("Engines (") } === originalEnginesItem)
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
    }

    @Test func testRunningEngineStatusAppearanceDefersRebuildUntilMenuCloses() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalItems = controller.menu.items
        let originalStatus = try #require(originalItems.first(where: isRunningEngineStatusItem))
        #expect(originalStatus.title == "1 engine running")
        let originalEnginesItem = try #require(originalItems.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.instances[0].state = .stopped
        await controller.refresh().value

        #expect(controller.menu.items.count == originalItems.count)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(controller.menu.items[0] === originalStatus)
        #expect(originalEnginesItem.title == "Engines (1 running)")
        #expect(originalEnginesItem.submenu === originalEnginesMenu)

        controller.menuDidClose(originalEnginesMenu)
        await drainMainQueue()
        #expect(controller.menu.items[0] === originalStatus)

        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        #expect(controller.menu.items[0].title == "Show Metrics")
        #expect(!controller.menu.items.contains(where: isRunningEngineStatusItem))
        let updatedEnginesItem = try #require(controller.menu.items.first { $0.title == "Engines (0 running)" })
        #expect(updatedEnginesItem !== originalEnginesItem)
    }

    @Test func testRunningEngineStatusCountUpdatesInPlaceWhileMenuIsOpen() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running),
            EngineInstance(instanceId: "two", state: .stopped)
        ]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalItems = controller.menu.items
        let originalStatus = try #require(originalItems.first(where: isRunningEngineStatusItem))
        let originalEnginesItem = try #require(originalItems.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)
        #expect(originalStatus.title == "1 engine running")

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.instances[1].state = .running
        await controller.refresh().value

        #expect(controller.menu.items.count == originalItems.count)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(controller.menu.items[0] === originalStatus)
        #expect(originalStatus.title == "2 engines running")
        #expect(originalStatus.image?.accessibilityDescription == "2 engines running")
        #expect(originalEnginesItem.title == "Engines (2 running)")
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
    }

    @Test func testSubmenuCloseKeepsParentMenuRedrawGuard() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 10))
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalItems = controller.menu.items
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)
        let originalAliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        let originalAliasesMenu = try #require(originalAliasesItem.submenu)
        #expect(originalEnginesMenu.delegate != nil)
        #expect(originalAliasesMenu.delegate != nil)

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 90))
        await controller.refresh().value
        controller.menuDidClose(originalEnginesMenu)
        await drainMainQueue()

        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 50))
        await controller.refresh().value

        #expect(controller.menu.items.count == originalItems.count)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        let chartViews = originalEnginesMenu.items.compactMap { $0.view as? MetricChartView }
        #expect(chartViews.contains { $0.row.label == "CPU" && $0.row.current == 50 })

        controller.menuDidClose(controller.menu)
        await drainMainQueue()

        #expect(controller.menu.items.first { $0.title.hasPrefix("Engines (") } === originalEnginesItem)
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        #expect(chartViews.contains { $0.row.label == "CPU" && $0.row.current == 50 })
    }

    @Test func testAdditionalEngineDefersRebuildUntilAllMenusClose() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalItems = controller.menu.items
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.instances.append(EngineInstance(instanceId: "two", state: .running))
        await controller.refresh().value

        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        #expect(!originalEnginesMenu.items.contains { $0.title == "two — running" })

        controller.menuDidClose(originalEnginesMenu)
        await drainMainQueue()
        #expect(controller.menu.items.first { $0.title.hasPrefix("Engines (") } === originalEnginesItem)

        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        let updatedEnginesItem = try #require(controller.menu.items.first { $0.title == "Engines (2 running)" })
        #expect(updatedEnginesItem !== originalEnginesItem)
        #expect(updatedEnginesItem.submenu?.items.contains { $0.title == "two — running" } == true)
    }

    @Test func testChangedChartStructureDefersRebuildUntilClose() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(
            gpus: [GpuStat(index: 0, utilization: 10)],
            cpu: CpuStat(utilization: 10),
            speed: 5
        )
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)
        let originalItems = originalEnginesMenu.items
        let originalLabels = originalItems.compactMap { ($0.view as? MetricChartView)?.row.label }
        #expect(originalLabels == ["CPU", "GPU 0", "Speed"])

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 90))
        await controller.refresh().value

        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        for (current, original) in zip(originalEnginesMenu.items, originalItems) {
            #expect(current === original)
        }
        let deferredLabels = originalItems.compactMap { ($0.view as? MetricChartView)?.row.label }
        #expect(deferredLabels == originalLabels)

        controller.menuDidClose(originalEnginesMenu)
        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        let updatedEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let updatedLabels = updatedEnginesItem.submenu?.items.compactMap { ($0.view as? MetricChartView)?.row.label } ?? []
        #expect(updatedLabels == ["CPU"])
    }

    @Test func testEngineSubmenuOmitsUnavailableAndDuplicateMetricRows() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics()
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        let enginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let enginesMenu = try #require(enginesItem.submenu)
        let chartViews = enginesMenu.items.compactMap { $0.view as? MetricChartView }
        let titles = enginesMenu.items.map(\.title)
        #expect(chartViews.isEmpty)
        #expect(titles.contains("Identity: Unavailable"))
        #expect(titles.contains("Uptime: Unavailable"))
        #expect(!titles.contains("Metrics: Unavailable"))
        #expect(!titles.contains("ETA: Unavailable"))
        #expect(!titles.contains("Requests in flight: Unavailable"))
        #expect(!titles.contains("Generation tokens: Unavailable"))

        client.metricsResponse = EngineMetrics(
            tokens: TokenStats(running: 0, generationTokens: 100),
            gpus: [GpuStat(index: 0, name: "Apple M4", utilization: 90)],
            cpu: CpuStat(utilization: 25),
            promptEtaSeconds: 30
        )
        await controller.refresh().value

        let updatedEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let updatedTitles = updatedEnginesItem.submenu?.items.map(\.title) ?? []
        let updatedCharts = updatedEnginesItem.submenu?.items.compactMap { $0.view as? MetricChartView } ?? []
        #expect(updatedTitles.contains("ETA: 30s"))
        #expect(updatedTitles.contains("Requests in flight: 0"))
        #expect(updatedTitles.contains("Generation tokens: 100"))
        #expect(!updatedTitles.contains("Apple M4: 90%"))
        #expect(!updatedTitles.contains("CPU: 25%"))
        #expect(updatedCharts.contains { $0.row.label == "CPU" && $0.row.current == 25 })
        #expect(updatedCharts.contains { $0.row.label == "GPU 0" && $0.row.current == 90 })
    }

    @Test func testAliasChangeDefersRebuildUntilAllMenusClose() async throws {
        let client = FakeDaemonClient()
        client.aliases = [Alias(name: "one")]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalAliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        let originalAliasesMenu = try #require(originalAliasesItem.submenu)
        let originalItems = originalAliasesMenu.items

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalAliasesMenu)
        client.aliases = [Alias(name: "two")]
        await controller.refresh().value

        #expect(originalAliasesItem.submenu === originalAliasesMenu)
        for (current, original) in zip(originalAliasesMenu.items, originalItems) {
            #expect(current === original)
        }
        #expect(originalAliasesMenu.items.contains { $0.title == "Start one" })
        #expect(!originalAliasesMenu.items.contains { $0.title == "Start two" })

        controller.menuDidClose(originalAliasesMenu)
        await drainMainQueue()
        #expect(controller.menu.items.first { $0.title == "Aliases" } === originalAliasesItem)

        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        let updatedAliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        #expect(updatedAliasesItem !== originalAliasesItem)
        #expect(updatedAliasesItem.submenu?.items.contains { $0.title == "Start two" } == true)
        #expect(updatedAliasesItem.submenu?.items.contains { $0.title == "Start one" } == false)
    }

    @Test func testExplicitActionAlsoDefersMenuUpdateWhileOpen() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalItems = controller.menu.items

        controller.menuWillOpen(controller.menu)
        await controller.stopAll(confirmed: false).value

        #expect(controller.errorMessage?.contains("confirmation") == true)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }

        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        #expect(allMenuItems(controller.menu).contains { $0.title == controller.errorMessage })
    }

    @Test func testConnectedMenuUsesSubmenusAndRunningCount() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "running", state: .running),
            EngineInstance(instanceId: "stopped", state: .stopped),
            EngineInstance(instanceId: "crashed", state: .crashed)
        ]
        client.aliases = [Alias(name: "registered")]
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        let enginesItem = try #require(controller.menu.items.first { $0.title == "Engines (1 running)" })
        let aliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        #expect(enginesItem.submenu?.items.contains { $0.title == "Stop All Engines…" } == true)
        #expect(aliasesItem.submenu?.items.contains { $0.title == "Reload Aliases" } == true)
        #expect(!controller.menu.items.contains { $0.title == "Stop All Engines…" })
        #expect(!controller.menu.items.contains { $0.title == "Reload Aliases" })
        #expect(allMenuItems(controller.menu).contains { $0.title == "Start registered" })
    }

    @Test func testAccessibilityAnnouncementsAreSanitisedAndQuietForUnchangedPolls() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        client.pingResponse = PingResponse(status: "ok", version: "secret-version")
        let controller = MenuBarController(
            client: client,
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { announcements.append($0); return true }
        )
        await controller.refresh().value
        let initialAnnouncement = announcements.joined(separator: " ")
        #expect(initialAnnouncement.contains("Daemon connected."))
        #expect(initialAnnouncement.contains("Daemon version updated."))
        #expect(initialAnnouncement.contains("secret-version") == false)
        #expect(initialAnnouncement.contains("1 engine running."))

        let application = NSApplication.shared
        let keyWindow = application.keyWindow
        let responder = keyWindow?.firstResponder
        let count = announcements.count
        await controller.refresh().value
        #expect(announcements.count == count)
        #expect(application.keyWindow === keyWindow)
        #expect(application.keyWindow?.firstResponder === responder)

        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 75))
        await controller.refresh().value
        #expect(announcements.count > count)
        #expect(announcements.last?.contains("Engine metrics updated.") == true)

        client.pingError = DaemonClientError.httpStatus(500, "secret-policy")
        await controller.refresh().value
        #expect(announcements.last?.contains("Daemon status needs attention.") == true)
        #expect(announcements.last?.contains("secret-policy") == false)
    }

    @Test func testFailedAnnouncementDeliveryRemainsQueued() async throws {
        var deliveryEnabled = false
        var announcements: [String] = []
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { message in
                if deliveryEnabled { announcements.append(message) }
                return deliveryEnabled
            }
        )
        await controller.refresh().value
        #expect(announcements.isEmpty)

        deliveryEnabled = true
        controller.deliverPendingAccessibilityAnnouncement()
        #expect(announcements.count == 1)
        controller.deliverPendingAccessibilityAnnouncement()
        #expect(announcements.count == 1)
    }

    @Test func testRevertBeforeRetryNeverDeliversStaleSnapshot() async throws {
        var deliveryEnabled = true
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        let controller = MenuBarController(
            client: client,
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { message in
                if deliveryEnabled { announcements.append(message) }
                return deliveryEnabled
            }
        )
        await controller.refresh().value
        #expect(announcements.count == 1)

        deliveryEnabled = false
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 75))
        await controller.refresh().value
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        await controller.refresh().value
        #expect(announcements.count == 1)

        deliveryEnabled = true
        controller.deliverPendingAccessibilityAnnouncement()
        #expect(announcements.count == 1)

        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 50))
        await controller.refresh().value
        #expect(announcements.count == 2)
        #expect(announcements.last?.contains("Engine metrics updated.") == true)
    }

    @Test func testOpenMenuDefersAnnouncementUntilClose() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        let (controller, _, _) = makeController(
            client: client,
            announce: { announcements.append($0); return true }
        )
        await controller.refresh().value
        #expect(announcements.count == 1)

        controller.menuWillOpen(controller.menu)
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 75))
        await controller.refresh().value
        #expect(announcements.count == 1)

        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        #expect(announcements.count == 2)
        #expect(announcements.last?.contains("Engine metrics updated.") == true)
    }

    @Test func testUptimeOnlyChangeDoesNotAnnounceMetricsUpdate() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running, uptimeSeconds: 1)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        let (controller, _, _) = makeController(
            client: client,
            announce: { announcements.append($0); return true }
        )
        await controller.refresh().value
        let count = announcements.count

        client.instances = [EngineInstance(instanceId: "one", state: .running, uptimeSeconds: 2)]
        await controller.refresh().value
        #expect(announcements.count == count)
    }

    @Test func testChildControllersShareOneSanitisedAnnouncementRecorder() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.pingResponse = PingResponse(status: "ok", version: "secret-version")
        let controller = MenuBarController(
            client: client,
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { announcements.append($0); return true },
            settingsWindowOpener: { _ in },
            windowPresentation: testWindowPresentation()
        )
        let settings = try #require(controller.settingsWindowController)
        let about = try #require(controller.aboutWindowController)
        let logs = try #require(controller.logWindowController)
        defer {
            settings.window?.close()
            about.window?.close()
            logs.window?.close()
        }

        settings.show(destination: .daemonConnection)
        await about.show().value
        await logs.show(instanceId: "engine-secret").value

        let joined = announcements.joined(separator: " ")
        #expect(joined.contains("Daemon Connection settings"))
        #expect(joined.contains("Loading daemon version."))
        #expect(joined.contains("Daemon version updated."))
        #expect(joined.contains("Loading logs."))
        #expect(joined.contains("Logs loaded."))
        #expect(joined.contains("secret-version") == false)
        #expect(joined.contains("engine-secret") == false)
    }

    @Test func testStatusItemHasAccessibleApplicationNameAndRole() async throws {
        let controller = MenuBarController(
            client: FakeDaemonClient(),
            defaults: UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!,
            environment: ["SPINLOOP_CONFIG_DIR": "/tmp/config"],
            announce: { _ in true }
        )
        await controller.start().value
        defer {
            controller.stopPolling()
            if let item = controller.statusItem {
                NSStatusBar.system.removeStatusItem(item)
            }
        }

        let item = try #require(controller.statusItem)
        let button = try #require(item.button)
        #expect(button.accessibilityLabel() == "Spinloop Desktop")
        #expect(button.accessibilityHelp() == "Open Spinloop Desktop menu")
        #expect(button.accessibilityRole() == .menuButton)
        #expect(button.toolTip == "Spinloop Desktop")
        #expect(item.menu === controller.menu)
    }

    @Test func testEngineSubmenuContainsInlineChartViews() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(
            cpu: CpuStat(utilization: 25),
            speed: 12.5,
            history: [HistorySample(time: 1, cpu: 10), HistorySample(time: 2, cpu: 20)]
        )
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        let enginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let chartViews = enginesItem.submenu?.items.compactMap { $0.view as? MetricChartView } ?? []
        #expect(chartViews.map { $0.row.label } == ["CPU", "Speed"])
        #expect(chartViews.contains { $0.row.label == "CPU" && $0.row.samples.count == 2 })
        #expect(chartViews.contains { $0.row.label == "Speed" })
        let chartItems = enginesItem.submenu?.items.filter { $0.view is MetricChartView } ?? []
        #expect(chartItems.allSatisfy { !$0.isEnabled })
        for item in chartItems {
            let view = try #require(item.view as? MetricChartView)
            #expect(item.accessibilityLabel() == view.accessibilitySummary)
            #expect(item.toolTip == view.accessibilitySummary)
            #expect(view.isAccessibilityElement())
        }
    }

    @Test func testMachineSectionAppearsOnceAboveEngineSections() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running),
            EngineInstance(instanceId: "two", state: .running)
        ]
        client.metricsResponse = EngineMetrics(
            cpu: CpuStat(utilization: 25),
            speed: 12.5,
            history: [HistorySample(time: 1, cpu: 10)]
        )
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        let enginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let enginesMenu = try #require(enginesItem.submenu)
        let items = enginesMenu.items
        #expect(items.first?.title == "Machine")
        #expect(items[1].title == "CPU")
        #expect(items[1].view is MetricChartView)
        #expect(items[2].isSeparatorItem)

        // Host rows appear once in the machine section; each engine keeps only
        // its own speed chart below.
        let chartViews = items.compactMap { $0.view as? MetricChartView }
        #expect(chartViews.filter { $0.row.label == "CPU" }.count == 1)
        #expect(chartViews.filter { $0.row.label == "Speed" }.count == 2)
        #expect(items.contains { $0.title == "one — running" })
        #expect(items.contains { $0.title == "two — running" })
    }

    @Test func testNoMachineDataOmitsMachineSection() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics()
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value

        let enginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let enginesMenu = try #require(enginesItem.submenu)
        #expect(!enginesMenu.items.contains { $0.title == "Machine" })
        #expect(enginesMenu.items.first?.title == "one — running")
        #expect(enginesMenu.items.compactMap { $0.view as? MetricChartView }.isEmpty)
    }

    @Test func testMachineChartUpdatesLiveWhileSubmenuOpen() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 10))
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 90))
        await controller.refresh().value

        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        let cpuChart = try #require(
            originalEnginesMenu.items.compactMap { $0.view as? MetricChartView }.first { $0.row.label == "CPU" }
        )
        #expect(cpuChart.row.current == 90)
    }

    @Test func testMachineRowAppearingDefersRebuildUntilClose() async throws {
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 10))
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let originalEnginesMenu = try #require(originalEnginesItem.submenu)
        #expect(!originalEnginesMenu.items.contains { $0.title == "GPU 0" })

        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(originalEnginesMenu)
        client.metricsResponse = EngineMetrics(
            gpus: [GpuStat(index: 0, utilization: 50)],
            cpu: CpuStat(utilization: 90)
        )
        await controller.refresh().value

        // The GPU row changes the machine section's structure, so the open
        // menu keeps its original items and values until all menus close.
        #expect(originalEnginesItem.submenu === originalEnginesMenu)
        #expect(!originalEnginesMenu.items.contains { $0.title == "GPU 0" })
        let cpuChart = try #require(
            originalEnginesMenu.items.compactMap { $0.view as? MetricChartView }.first { $0.row.label == "CPU" }
        )
        #expect(cpuChart.row.current == 10)

        controller.menuDidClose(originalEnginesMenu)
        controller.menuDidClose(controller.menu)
        await drainMainQueue()
        let updatedEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })
        let updatedCharts = updatedEnginesItem.submenu?.items.compactMap { $0.view as? MetricChartView } ?? []
        #expect(updatedCharts.map { $0.row.label } == ["CPU", "GPU 0"])
        #expect(updatedCharts.contains { $0.row.label == "CPU" && $0.row.current == 90 })
    }

    @Test func testAliasStartUsesOnlyAliasNameAndSurfacesSanitisedFailure() async throws {
        let (controller, client, defaults) = makeController()
        defaults.set("/tmp", forKey: AppSettings.configDirectoryKey)
        await controller.refresh().value
        let alias = Alias(name: "registered", reference: "/tmp/private/Spinloop?token=source-secret")
        await controller.startAlias(alias).value
        #expect(client.aliasStartNames == ["registered"])
        #expect(controller.lastStartedInstanceID == "new-instance")
        #expect(allMenuItems(controller.menu).contains { $0.title == "Started instance: new-instance" })

        client.aliasStartError = DaemonClientError.httpStatus(500, "start failed with source-secret")
        await controller.startAlias(alias).value
        #expect(controller.lastStartedInstanceID == nil)
        #expect(controller.errorMessage?.contains("HTTP 500") == true)
        #expect(controller.errorMessage?.contains("start failed") != true)
        #expect(controller.errorMessage?.contains("source-secret") != true)
    }

    @Test func testMissingAliasStartInstanceIDDoesNotReportSuccess() async {
        let client = FakeDaemonClient()
        client.aliasStartResponse = AliasStartResponse(instanceId: nil, state: .running)
        let (controller, _, _) = makeController(client: client)
        await controller.refresh().value
        let listCountBeforeStart = client.listCount

        await controller.startAlias(Alias(name: "registered", reference: "/tmp/Spinloop")).value

        #expect(controller.lastStartedInstanceID == nil)
        #expect(controller.errorMessage?.contains("instance ID") == true)
        #expect(client.listCount == listCountBeforeStart, "a missing identity must not trigger a successful-start refresh")
    }

    @Test func testRemotePlainHTTPAliasStartIsRejectedBeforeTransport() async {
        let transport = ControllerTransport()
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://daemon.example.com:4242")!,
            token: "remote-secret",
            transport: transport
        )
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        let controller = MenuBarController(client: client, defaults: defaults, environment: [:], announce: { _ in true })

        await controller.refresh().value
        await controller.startAlias(Alias(name: "registered", reference: "/tmp/Spinloop")).value

        #expect(transport.requests.isEmpty)
        #expect(controller.lastStartedInstanceID == nil)
        #expect(controller.errorMessage?.contains("daemon.example.com") != true)
        #expect(controller.errorMessage?.contains("remote-secret") != true)
    }

    @Test func testVersionOnlyRefreshRetainsMenuAndAnnouncesVersion() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.pingResponse = PingResponse(status: "ok", version: "1.0.0")
        let (controller, _, _) = makeController(
            client: client,
            announce: { announcements.append($0); return true }
        )
        await controller.refresh().value
        let originalItems = controller.menu.items
        let originalEnginesItem = try #require(controller.menu.items.first { $0.title.hasPrefix("Engines (") })

        client.pingResponse = PingResponse(status: "ok", version: "2.0.0")
        await controller.refresh().value

        #expect(controller.menu.items.count == originalItems.count)
        for (current, original) in zip(controller.menu.items, originalItems) {
            #expect(current === original)
        }
        #expect(controller.menu.items.first { $0.title.hasPrefix("Engines (") } === originalEnginesItem)
        #expect(announcements.last?.contains("Daemon version updated.") == true)
    }

    @Test func testAliasReferenceOnlyChangeDoesNotRebuildOrAnnounce() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.aliases = [Alias(name: "one", reference: "/tmp/one")]
        let (controller, _, _) = makeController(
            client: client,
            announce: { announcements.append($0); return true }
        )
        await controller.refresh().value
        let originalAliasesItem = try #require(controller.menu.items.first { $0.title == "Aliases" })
        let originalAliasesMenu = try #require(originalAliasesItem.submenu)
        let announcementCount = announcements.count

        client.aliases = [Alias(name: "one", reference: "/tmp/two")]
        await controller.refresh().value

        #expect(controller.menu.items.first { $0.title == "Aliases" } === originalAliasesItem)
        #expect(originalAliasesItem.submenu === originalAliasesMenu)
        #expect(announcements.count == announcementCount)
    }

    @Test func testDisconnectDoesNotAnnounceEngineMetricsAsCurrent() async throws {
        var announcements: [String] = []
        let client = FakeDaemonClient()
        client.instances = [EngineInstance(instanceId: "one", state: .running)]
        client.metricsResponse = EngineMetrics(cpu: CpuStat(utilization: 25))
        let (controller, _, _) = makeController(
            client: client,
            announce: { announcements.append($0); return true }
        )
        await controller.refresh().value
        client.metricsError = DaemonClientError.httpStatus(500, "metrics unavailable")
        await controller.refresh().value
        client.pingError = DaemonClientError.transportFailure
        await controller.refresh().value

        let last = try #require(announcements.last)
        #expect(last.contains("Daemon disconnected."))
        #expect(!last.contains("0 engines running"))
        #expect(!last.contains("Engine metrics are current"))
        #expect(!last.contains("Engine metrics updated"))
    }

    @Test func testProcessTokenAndClientAreSharedByAliasStartListMetricsAndStop() async throws {
        let transport = ControllerTransport()
        let defaults = UserDefaults(suiteName: "SpinloopDesktopTests-\(UUID().uuidString)")!
        let controller = MenuBarController(
            defaults: defaults,
            environment: ["SPINLOOP_API_TOKEN": "controller-process-secret"],
            announce: { _ in true },
            daemonTransport: transport
        )
        let alias = Alias(name: "registered", reference: "/tmp/private/Spinloop?token=source-secret")

        await controller.refresh().value
        await controller.startAlias(alias).value
        await controller.refresh().value
        await controller.stopInstance("one").value

        let paths = transport.requests.map { $0.url?.path }
        #expect(paths.contains("/v1/aliases/registered/start"))
        #expect(paths.contains("/v1/engines"))
        #expect(paths.contains("/v1/engines/one/metrics"))
        #expect(paths.contains("/v1/stop"))
        #expect(!paths.contains("/v1/start"))
        for request in transport.requests {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer controller-process-secret")
            #expect(request.url?.absoluteString.contains("controller-process-secret") != true)
            if let body = request.httpBody {
                let text = String(decoding: body, as: UTF8.self)
                #expect(!text.contains("controller-process-secret"))
                #expect(!text.contains("source-secret"))
                #expect(!text.contains("engineApiKey"))
            }
        }
        let aliasRequest = try #require(
            transport.requests.first { $0.url?.path == "/v1/aliases/registered/start" }
        )
        let aliasBody = String(data: aliasRequest.httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(aliasBody.isEmpty || aliasBody == "{}")
        #expect(controller.errorMessage == nil)
    }

    @Test func testLaunchHarnessShownOnlyForRunningLaunchableEngines() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "running", state: .running, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931)),
            EngineInstance(instanceId: "stopped", state: .stopped, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931)),
            EngineInstance(instanceId: "crashed", state: .crashed, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931)),
            EngineInstance(instanceId: "no-port", state: .running, runner: "llamacpp", model: "org/model"),
            EngineInstance(instanceId: "no-model", state: .running, runner: "llamacpp", engine: EngineEndpoint(port: 9931))
        ]
        let (controller, _, _) = makeController(client: client, connection: harnessConnection())
        await controller.refresh().value

        let harnessItems = allMenuItems(controller.menu).filter { $0.title == "Launch Harness" }
        #expect(harnessItems.count == 1)
        #expect((harnessItems.first?.representedObject as? String) == "running")
    }

    @Test func testLaunchHarnessItemRunsTerminalScriptWithDiscoveredCLI() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", servedName: "my-model", contextSize: 32768, engine: EngineEndpoint(port: 9931))
        ]
        let runner = FakeHarnessTerminalRunner()
        let (controller, _, _) = makeController(client: client, connection: harnessConnection(), harnessTerminalRunner: runner)
        await controller.refresh().value
        let item = try #require(allMenuItems(controller.menu).first { $0.title == "Launch Harness" })
        let action = try #require(item.action)

        NSApplication.shared.sendAction(action, to: item.target, from: item)

        #expect(runner.scripts.count == 1)
        let script = runner.scripts.first ?? []
        #expect(script.contains { $0.contains("tell application \"Terminal\"") })
        let joined = script.joined(separator: " ")
        #expect(joined.contains("'/bin/echo' 'harness' 'add' '-p' 'llamacpp' '-m' 'my-model' '-u' 'http://127.0.0.1:9931/v1' '-c' '32768' && '/bin/echo' 'harness' 'open'"))
    }

    @Test func testLaunchHarnessUsesStoredTerminalOverride() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931))
        ]
        let runner = FakeHarnessTerminalRunner()
        let (controller, _, defaults) = makeController(client: client, connection: harnessConnection(), harnessTerminalRunner: runner)
        defaults.set("iTerm2", forKey: AppSettings.terminalProgramKey)
        await controller.refresh().value

        controller.launchHarness(instanceId: "one")

        #expect(runner.scripts.count == 1)
        let script = runner.scripts.first ?? []
        #expect(script.contains { $0.contains("tell application \"iTerm\" to create window with default profile") })
        #expect(script.contains { $0.contains("write text") })
    }

    @Test func testLaunchHarnessDoesNotRunWhenEngineNoLongerRunning() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931))
        ]
        let runner = FakeHarnessTerminalRunner()
        let (controller, _, _) = makeController(client: client, connection: harnessConnection(), harnessTerminalRunner: runner)
        await controller.refresh().value

        client.instances = [
            EngineInstance(instanceId: "one", state: .stopped, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931))
        ]
        await controller.refresh().value
        controller.launchHarness(instanceId: "one")

        #expect(runner.scripts.isEmpty)
        #expect(controller.errorMessage?.contains("not running") == true)
    }

    @Test func testLaunchHarnessShownFromMetricsModelWhenInstanceLacksOne() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", engine: EngineEndpoint(port: 9931))
        ]
        client.metricsResponse = EngineMetrics(modelId: "metrics/model")
        let (controller, _, _) = makeController(client: client, connection: harnessConnection())
        await controller.refresh().value

        #expect(allMenuItems(controller.menu).contains { $0.title == "Launch Harness" })
    }

    @Test func testLaunchHarnessFallsBackToBareSpinloopWhenConfiguredCLIIsInvalid() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931))
        ]
        let connection = ResolvedDaemonConnection(
            configurationDirectory: "/tmp/spinloop-test",
            cliPath: "/no/such/spinloop",
            socketPath: "/tmp/spinloop-test/daemon.sock",
            endpoint: .unix(socketPath: "/tmp/spinloop-test/daemon.sock")
        )
        let runner = FakeHarnessTerminalRunner()
        let (controller, _, _) = makeController(client: client, connection: connection, harnessTerminalRunner: runner)
        await controller.refresh().value

        controller.launchHarness(instanceId: "one")

        #expect(runner.scripts.count == 1)
        #expect((runner.scripts.first ?? []).joined(separator: " ").contains("'spinloop' 'harness' 'add'"))
    }

    @Test func testLaunchHarnessUnknownInstanceOpensNothing() async throws {
        let client = FakeDaemonClient()
        let runner = FakeHarnessTerminalRunner()
        let (controller, _, _) = makeController(client: client, connection: harnessConnection(), harnessTerminalRunner: runner)
        await controller.refresh().value

        controller.launchHarness(instanceId: "missing")

        #expect(runner.scripts.isEmpty)
        #expect(controller.errorMessage?.contains("not running") == true)
    }

    @Test func testLaunchHarnessFailureIsSanitisedMenuError() async throws {
        let client = FakeDaemonClient()
        client.instances = [
            EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", engine: EngineEndpoint(port: 9931))
        ]
        let runner = FakeHarnessTerminalRunner()
        runner.error = HarnessLaunchError.terminalLaunchFailed
        let (controller, _, _) = makeController(client: client, connection: harnessConnection(), harnessTerminalRunner: runner)
        await controller.refresh().value

        controller.launchHarness(instanceId: "one")

        #expect(runner.scripts.isEmpty)
        #expect(controller.errorMessage?.contains("Could not open a terminal") == true)
    }
}
