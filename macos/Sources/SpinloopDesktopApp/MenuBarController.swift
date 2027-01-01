import AppKit
import SpinloopDesktopCore

/// The computed presentation of one engine instance, shared by the **Engines**
/// submenu sections and the metrics window so both show the same values.
struct EngineMenuSnapshot: Equatable {
    let instanceID: String?
    let heading: String
    let identity: String
    let uptime: String
    let charts: [MetricChartRow]
    let metricLines: [String]
    let actionID: String?
    let harnessLaunchable: Bool

    func hasSameStructure(as other: EngineMenuSnapshot) -> Bool {
        instanceID == other.instanceID &&
            actionID == other.actionID &&
            harnessLaunchable == other.harnessLaunchable &&
            charts.map(\.label) == other.charts.map(\.label) &&
            metricLines.count == other.metricLines.count
    }
}

private struct EngineMenuItemMetadata {
    enum Kind {
        case heading
        case identity
        case uptime
        case chart(label: String)
        case metricLine(index: Int)
    }

    let engineIndex: Int
    let kind: Kind
}

private struct MachineMenuItemMetadata {
    enum Kind {
        case heading
        case chart(label: String)
    }

    let kind: Kind
}

private enum RunningEngineStatusMenuItemMetadata {
    case status
}

private struct LifecycleMenuSnapshot: Equatable {
    let startVisible: Bool
    let stopVisible: Bool
    let startEnabled: Bool
    let stopEnabled: Bool
}

private struct EngineMetricSignature: Equatable {
    let charts: [MetricChartRow]
    let metricLines: [String]
}

private struct EngineAnnouncementSignature: Equatable {
    let heading: String
    let identity: String
    let charts: [MetricChartRow]
    let metricLines: [String]
    let actionID: String?
}

private struct AliasMenuSignature: Equatable {
    let name: String
    let status: String
}

private func aliasMenuSignatures(_ aliases: [Alias]) -> [AliasMenuSignature] {
    aliases.map { AliasMenuSignature(name: $0.name, status: $0.status) }
}

private struct MenuSnapshot: Equatable {
    let lifecycle: LifecycleMenuSnapshot
    let lifecycleMessage: String?
    let daemonVersion: String?
    let stale: Bool
    let errorMessage: String?
    let lastStartedInstanceID: String?
    let isDaemonConnected: Bool
    let runningCount: Int
    let machineCharts: [MetricChartRow]
    let engines: [EngineMenuSnapshot]
    let aliases: [Alias]

    func hasSamePresentation(as other: MenuSnapshot) -> Bool {
        lifecycle == other.lifecycle &&
            lifecycleMessage == other.lifecycleMessage &&
            stale == other.stale &&
            errorMessage == other.errorMessage &&
            lastStartedInstanceID == other.lastStartedInstanceID &&
            isDaemonConnected == other.isDaemonConnected &&
            runningCount == other.runningCount &&
            machineCharts == other.machineCharts &&
            engines == other.engines &&
            aliasMenuSignatures(aliases) == aliasMenuSignatures(other.aliases)
    }
}

@MainActor
public final class MenuBarController: NSObject, NSMenuDelegate {
    public let defaults: UserDefaults
    public let environment: [String: String]
    public private(set) var client: DaemonClient
    public private(set) var starter: AliasStarter
    public let pollingIntervalNanoseconds: UInt64
    public private(set) var logWindowController: LogWindowController?
    public private(set) var settingsWindowController: SettingsWindowController?
    public private(set) var aboutWindowController: AboutWindowController?
    public private(set) var metricsWindowController: MetricsWindowController?
    public private(set) var connection: ResolvedDaemonConnection?
    public private(set) var isDaemonConnected = false
    public private(set) var daemonVersion: String?
    public let daemonProcessController: any DaemonProcessControlling

    public private(set) var aliases: [Alias] = []
    public private(set) var instances: [EngineInstance] = []
    public private(set) var metrics: [String: EngineMetrics] = [:]
    public private(set) var stale = false
    public private(set) var lastStartedInstanceID: String?
    public var errorMessage: String? {
        let message = [aliasErrorMessage, daemonErrorMessage, lifecycleErrorMessage, harnessErrorMessage].compactMap { $0 }.joined(separator: "\n")
        return message.isEmpty ? nil : message
    }
    private var aliasErrorMessage: String?
    private var daemonErrorMessage: String?
    private var lifecycleErrorMessage: String?
    private var harnessErrorMessage: String?
    private var connectionConfigurationError: String?
    private let daemonTokenProvider: (any DaemonTokenProviding)?
    private let daemonTransport: (any HTTPTransport)?
    private let harnessTerminalRunner: any HarnessTerminalRunning
    private let windowPresentation: WindowPresentation
    private let announce: (String) -> Bool

    public private(set) var statusItem: NSStatusItem?
    public private(set) var menu = NSMenu()
    private var refreshTask: Task<Void, Never>?
    private var pollingTask: Task<Void, Never>?
    private var lifecycleTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private var initialConnectionAttempt = true
    private var renderedMenuSnapshot: MenuSnapshot?
    private var lastAnnouncedMenuSnapshot: MenuSnapshot?
    private var pendingMenuSnapshot: MenuSnapshot?
    let menuOpenState = MenuOpenState()
    var runAlert: (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }
    var terminateApplication: () -> Void = { NSApp.terminate(nil) }
    private var isMenuOpen: Bool {
        menuOpenState.isOpen
    }

    private var usesExplicitHTTPConnection: Bool {
        guard let connection else { return false }
        if case .http = connection.endpoint { return true }
        return false
    }

    private var runningEngineCount: Int {
        isDaemonConnected ? instances.filter { $0.state.isRunning }.count : 0
    }

    public convenience init(
        client: DaemonClient? = nil,
        starter: AliasStarter? = nil,
        defaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        pollingIntervalNanoseconds: UInt64 = 5_000_000_000,
        daemonTransport: (any HTTPTransport)? = nil,
        logWindowController: LogWindowController? = nil,
        connection: ResolvedDaemonConnection? = nil,
        daemonProcessController: (any DaemonProcessControlling)? = nil,
        settingsWindowController: SettingsWindowController? = nil,
        settingsWindowOpener: ((NSWindow) -> Void)? = nil,
        aboutWindowController: AboutWindowController? = nil,
        windowPresentation: WindowPresentation? = nil
    ) {
        self.init(
            client: client,
            starter: starter,
            defaults: defaults,
            environment: environment,
            announce: nil,
            pollingIntervalNanoseconds: pollingIntervalNanoseconds,
            daemonTransport: daemonTransport,
            logWindowController: logWindowController,
            connection: connection,
            daemonProcessController: daemonProcessController,
            settingsWindowController: settingsWindowController,
            settingsWindowOpener: settingsWindowOpener,
            aboutWindowController: aboutWindowController,
            windowPresentation: windowPresentation
        )
    }

    public init(
        client: DaemonClient? = nil,
        starter: AliasStarter? = nil,
        defaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        announce: ((String) -> Bool)?,
        pollingIntervalNanoseconds: UInt64 = 5_000_000_000,
        daemonTransport: (any HTTPTransport)? = nil,
        logWindowController: LogWindowController? = nil,
        connection: ResolvedDaemonConnection? = nil,
        daemonProcessController: (any DaemonProcessControlling)? = nil,
        settingsWindowController: SettingsWindowController? = nil,
        settingsWindowOpener: ((NSWindow) -> Void)? = nil,
        aboutWindowController: AboutWindowController? = nil,
        windowPresentation: WindowPresentation? = nil,
        harnessTerminalRunner: (any HarnessTerminalRunning)? = nil
    ) {
        self.defaults = defaults
        self.environment = environment
        self.pollingIntervalNanoseconds = pollingIntervalNanoseconds
        self.logWindowController = logWindowController
        self.settingsWindowController = settingsWindowController
        self.aboutWindowController = aboutWindowController
        self.daemonTransport = daemonTransport
        self.harnessTerminalRunner = harnessTerminalRunner ?? OSAScriptHarnessTerminalRunner()
        self.windowPresentation = windowPresentation ?? WindowPresentation()
        self.announce = announce ?? WindowLayout.deliverAnnouncement
        self.daemonProcessController = daemonProcessController ?? DaemonProcessController()
        let provider = ProcessDaemonTokenProvider(environment: environment)
        self.daemonTokenProvider = client == nil ? provider : nil

        var resolvedClient: DaemonClient
        var resolvedStarter: AliasStarter
        var resolvedConnection = connection
        var configurationError: String?
        if let client {
            resolvedClient = client
            resolvedStarter = starter ?? DaemonAliasStarter(client: client)
        } else {
            do {
                let resolved: ResolvedDaemonConnection
                if let connection {
                    resolved = connection
                } else {
                    let daemonURL: String?
                    if defaults.object(forKey: AppSettings.daemonURLKey) != nil {
                        daemonURL = defaults.string(forKey: AppSettings.daemonURLKey)
                    } else {
                        daemonURL = environment["SPINLOOP_DAEMON_URL"]
                    }
                    let settings = DaemonConnectionSettings(
                        cliPath: defaults.string(forKey: AppSettings.cliPathKey),
                        configurationDirectory: defaults.string(forKey: AppSettings.configDirectoryKey),
                        socketPath: defaults.string(forKey: AppSettings.socketPathKey),
                        daemonURL: daemonURL
                    )
                    resolved = try DaemonConnectionResolver.resolve(settings: settings, environment: environment)
                }
                resolvedConnection = resolved
                resolvedClient = try DaemonClientFactory.makeClient(
                    connection: resolved,
                    tokenProvider: provider,
                    transport: daemonTransport
                )
                resolvedStarter = starter ?? DaemonAliasStarter(client: resolvedClient)
            } catch {
                // Keep a typed client for source compatibility, but block all
                // refreshes until Settings repairs the invalid connection.
                let address = defaults.string(forKey: AppSettings.daemonURLKey)
                    ?? environment["SPINLOOP_DAEMON_URL"]
                    ?? "http://127.0.0.1:4242"
                let baseURL = URL(string: address) ?? URL(string: "http://127.0.0.1:4242")!
                resolvedConnection = nil
                resolvedClient = URLSessionDaemonClient(
                    baseURL: baseURL,
                    tokenProvider: provider,
                    transport: daemonTransport ?? URLSessionHTTPTransport()
                )
                resolvedStarter = starter ?? DaemonAliasStarter(client: resolvedClient)
                configurationError = error.localizedDescription
            }
        }
        self.client = resolvedClient
        self.starter = resolvedStarter
        self.connection = resolvedConnection
        self.connectionConfigurationError = configurationError
        super.init()
        menuOpenState.onMenuClosed = { [weak self] in
            DispatchQueue.main.async {
                self?.requestMenuUpdate()
            }
        }
        let childAnnounce: (String) -> Void = { [weak self] message in
            _ = self?.announce(message)
        }
        if self.logWindowController == nil {
            self.logWindowController = LogWindowController(
                client: resolvedClient,
                windowPresentation: self.windowPresentation,
                announce: childAnnounce
            )
        }
        if self.settingsWindowController == nil {
            self.settingsWindowController = SettingsWindowController(
                defaults: defaults,
                environment: environment,
                apply: { [weak self] settings in
                    guard let self else { return }
                    let resolved = try DaemonConnectionResolver.resolve(
                        settings: settings,
                        environment: self.environment
                    )
                    try self.applyConnection(resolved)
                    _ = self.refresh()
                },
                openWindow: settingsWindowOpener,
                windowPresentation: self.windowPresentation,
                announce: childAnnounce
            )
        }
        if self.aboutWindowController == nil {
            self.aboutWindowController = AboutWindowController(
                client: configurationError == nil ? resolvedClient : nil,
                windowPresentation: self.windowPresentation,
                announce: childAnnounce
            )
        } else {
            self.aboutWindowController?.updateClient(configurationError == nil ? resolvedClient : nil)
        }
        self.metricsWindowController = MetricsWindowController(
            windowPresentation: self.windowPresentation,
            showLogs: { [weak self] id in _ = self?.showLogs(id) }
        )
        menu.title = "Spinloop"
        menu.delegate = self
    }

    /// Applies a resolved connection to every component that uses the daemon.
    public func applyConnection(_ newConnection: ResolvedDaemonConnection) throws {
        let newClient = try DaemonClientFactory.makeClient(
            connection: newConnection,
            tokenProvider: daemonTokenProvider,
            transport: daemonTransport
        )
        client = newClient
        starter = DaemonAliasStarter(client: newClient)
        connection = newConnection
        connectionConfigurationError = nil
        initialConnectionAttempt = true
        isDaemonConnected = false
        daemonVersion = nil
        daemonErrorMessage = nil
        aliases = []
        instances = []
        metrics = [:]
        stale = false
        logWindowController?.updateClient(newClient)
        aboutWindowController?.updateClient(newClient)
    }

    @discardableResult
    public func start() -> Task<Void, Never> {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = SpinloopIcon.makeImage()
        item.button?.toolTip = SpinloopIcon.accessibilityName
        item.button?.setAccessibilityLabel(SpinloopIcon.accessibilityName)
        item.button?.setAccessibilityHelp("Open Spinloop Desktop menu")
        item.button?.setAccessibilityRole(.menuButton)
        item.menu = menu
        statusItem = item
        requestMenuUpdate()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.prepareDaemonForLaunch()
            guard !Task.isCancelled else { return }
            self.startPolling()
        }
        lifecycleTask = task
        return task
    }

    private func prepareDaemonForLaunch() async {
        guard let connection,
              !usesExplicitHTTPConnection,
              daemonProcessController.state == .idle,
              !FileManager.default.fileExists(atPath: connection.socketPath) else {
            _ = refresh()
            return
        }
        await startSpinloop().value
    }

    deinit {
        lifecycleTask?.cancel()
        pollingTask?.cancel()
        refreshTask?.cancel()
    }

    public func stopPolling() {
        lifecycleTask?.cancel()
        lifecycleTask = nil
        pollingTask?.cancel()
        pollingTask = nil
        refreshTask?.cancel()
        refreshTask = nil
    }

    /// Stops polling and terminates only a child owned by the process
    /// controller. External HTTP and read-only UDS connections have no child
    /// to signal.
    public func shutdown() async throws {
        stopPolling()
        guard daemonProcessController.state != .idle else { return }
        try await daemonProcessController.shutdown()
    }

    private func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let controller = self else { break }
                try? await Task.sleep(nanoseconds: controller.pollingIntervalNanoseconds)
                guard !Task.isCancelled else { break }
                _ = controller.refresh()
            }
        }
    }

    public func reloadAliases() {
        _ = refresh()
    }

    @discardableResult
    public func refresh() -> Task<Void, Never> {
        refreshTask?.cancel()
        refreshGeneration += 1
        let generation = refreshGeneration
        if let configurationError = connectionConfigurationError {
            initialConnectionAttempt = false
            isDaemonConnected = false
            daemonVersion = nil
            aliases = []
            instances = []
            metrics = [:]
            daemonErrorMessage = configurationError
            stale = false
            requestMenuUpdate()
            return Task {}
        }
        let task = Task { @MainActor in
            var pingSucceeded = false
            do {
                let ping = try await self.client.ping()
                pingSucceeded = true
                // Data and metrics requests are allowed only after the ping
                // has established an authenticated connection.
                let freshAliases = try await self.client.listAliases()
                let freshInstances = try await self.client.listInstances()
                var freshMetrics: [String: EngineMetrics] = [:]
                var metricsError: Error?
                for instance in freshInstances {
                    guard let id = instance.instanceId, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        continue
                    }
                    do {
                        freshMetrics[id] = try await self.client.metrics(instanceId: id)
                    } catch {
                        metricsError = metricsError ?? error
                    }
                }
                guard generation == self.refreshGeneration, !Task.isCancelled else { return }
                self.initialConnectionAttempt = false
                self.isDaemonConnected = true
                self.daemonVersion = ping.version
                self.aliases = freshAliases
                self.instances = freshInstances
                self.metrics = freshMetrics
                self.stale = metricsError != nil
                self.daemonErrorMessage = metricsError?.localizedDescription
                self.requestMenuUpdate()
            } catch {
                guard generation == self.refreshGeneration, !Task.isCancelled else { return }
                let suppressInitialError = !pingSucceeded && self.initialConnectionAttempt
                self.initialConnectionAttempt = false
                self.isDaemonConnected = false
                self.daemonVersion = nil
                self.aliases = []
                self.instances = []
                self.metrics = [:]
                self.stale = false
                self.daemonErrorMessage = suppressInitialError ? nil : error.localizedDescription
                self.requestMenuUpdate()
            }
        }
        refreshTask = task
        return task
    }

    private func configurationBlocked() -> Bool {
        guard connectionConfigurationError == nil && isDaemonConnected else {
            if let connectionConfigurationError {
                daemonErrorMessage = connectionConfigurationError
            }
            requestMenuUpdate()
            return true
        }
        return false
    }

    @discardableResult
    public func stopInstance(_ instanceId: String) -> Task<Void, Never> {
        if configurationBlocked() { return Task {} }
        do {
            let request = try StopPolicy.request(instanceId: instanceId)
            return Task { @MainActor in
                do {
                    try await self.client.stop(request)
                    self.stale = true
                    self.daemonErrorMessage = nil
                    self.requestMenuUpdate()
                    _ = self.refresh()
                } catch {
                    self.daemonErrorMessage = error.localizedDescription
                    self.requestMenuUpdate()
                }
            }
        } catch {
            daemonErrorMessage = error.localizedDescription
            requestMenuUpdate()
            return Task {}
        }
    }

    /// The UI calls this only after NSAlert confirmation. Keeping `confirmed`
    /// in the policy boundary makes an accidental direct call fail closed.
    @discardableResult
    public func stopAll(confirmed: Bool) -> Task<Void, Never> {
        if configurationBlocked() { return Task {} }
        do {
            let request = try StopPolicy.request(all: true, confirmed: confirmed)
            return Task { @MainActor in
                do {
                    try await self.client.stop(request)
                    self.stale = true
                    self.daemonErrorMessage = nil
                    self.requestMenuUpdate()
                    _ = self.refresh()
                } catch {
                    self.daemonErrorMessage = error.localizedDescription
                    self.requestMenuUpdate()
                }
            }
        } catch {
            daemonErrorMessage = error.localizedDescription
            requestMenuUpdate()
            return Task {}
        }
    }

    @discardableResult
    public func showLogs(_ instanceId: String) -> Task<Void, Never> {
        if configurationBlocked() { return Task {} }
        return logWindowController?.show(instanceId: instanceId) ?? Task {}
    }

    /// Opens the metrics window and renders the current snapshot: the machine
    /// charts and one section per running engine. Makes no daemon request.
    public func showMetrics() {
        metricsWindowController?.show(snapshot: makeMetricsWindowSnapshot())
    }

    /// Builds the metrics window snapshot from the current instances and
    /// metrics, using the same computed values as the **Engines** submenu.
    /// Stopped and crashed engines are excluded; the submenu still shows them.
    private func makeMetricsWindowSnapshot() -> MetricsWindowSnapshot {
        let machineCharts = isDaemonConnected
            ? MetricChartPresentation.machineRows(instances.map { $0.instanceId.flatMap { metrics[$0] } })
            : []
        let engines = isDaemonConnected
            ? instances.filter { $0.state.isRunning }.map { engineSnapshot(for: $0) }
            : []
        return MetricsWindowSnapshot(
            isDaemonConnected: isDaemonConnected,
            machineCharts: machineCharts,
            engines: engines
        )
    }

    /// Opens a terminal running `harness add` for the engine's reported
    /// endpoint, followed by `harness open`. Revalidates at click time: a
    /// stale menu entry for an engine that has since stopped launches
    /// nothing. This is a local terminal action and makes no daemon request.
    public func launchHarness(instanceId: String) {
        guard let instance = instances.first(where: { $0.instanceId == instanceId }),
              let launch = HarnessLaunch.make(
                  instance: instance,
                  metrics: instance.instanceId.flatMap { metrics[$0] }
              ) else {
            harnessErrorMessage = HarnessLaunchError.noLaunchableEngine.localizedDescription
            requestMenuUpdate()
            return
        }
        let executable = (try? CLIDiscovery.resolve(
            configured: connection?.cliPath,
            environment: environment
        )) ?? "spinloop"
        let program = TerminalProgram.resolve(
            override: defaults.string(forKey: AppSettings.terminalProgramKey),
            environment: environment
        )
        do {
            try harnessTerminalRunner.run(
                script: HarnessLauncher.script(program: program, command: launch.command(executable: executable))
            )
            harnessErrorMessage = nil
        } catch {
            harnessErrorMessage = HarnessLaunchError.terminalLaunchFailed.localizedDescription
        }
        requestMenuUpdate()
    }

    @discardableResult
    public func showAbout() -> Task<Void, Never> {
        if let configurationError = connectionConfigurationError {
            daemonErrorMessage = configurationError
            requestMenuUpdate()
        }
        return aboutWindowController?.show() ?? Task {}
    }

    @discardableResult
    public func startSpinloop() -> Task<Void, Never> {
        Task { @MainActor in
            guard !usesExplicitHTTPConnection else {
                lifecycleErrorMessage = "Local daemon controls are disabled while a daemon URL is configured. Open Settings to choose UDS."
                requestMenuUpdate()
                return
            }
            guard let connection else {
                lifecycleErrorMessage = "Daemon connection is not configured. Open Settings and try again."
                requestMenuUpdate()
                return
            }
            do {
                try await daemonProcessController.start(connection: connection, environment: environment)
                let udsConnection = ResolvedDaemonConnection(
                    configurationDirectory: connection.configurationDirectory,
                    cliPath: connection.cliPath,
                    socketPath: connection.socketPath,
                    endpoint: .unix(socketPath: connection.socketPath)
                )
                try applyConnection(udsConnection)
                // An empty stored URL is an explicit UDS selection and takes
                // precedence over an inherited HTTP URL on the next launch.
                defaults.set("", forKey: AppSettings.daemonURLKey)
                lifecycleErrorMessage = nil
                _ = refresh()
            } catch {
                lifecycleErrorMessage = error.localizedDescription
                requestMenuUpdate()
            }
        }
    }

    @discardableResult
    public func stopSpinloop(confirmed: Bool) -> Task<Void, Never> {
        Task { @MainActor in
            guard !usesExplicitHTTPConnection else {
                lifecycleErrorMessage = "Local daemon controls are disabled while a daemon URL is configured. Open Settings to choose UDS."
                requestMenuUpdate()
                return
            }
            do {
                try await daemonProcessController.stop(confirmed: confirmed)
                lifecycleErrorMessage = nil
                initialConnectionAttempt = true
                _ = refresh()
            } catch {
                lifecycleErrorMessage = error.localizedDescription
                requestMenuUpdate()
            }
        }
    }

    @discardableResult
    public func startAlias(_ alias: Alias) -> Task<Void, Never> {
        if configurationBlocked() { return Task {} }
        guard alias.status == "ok" else {
            aliasErrorMessage = DaemonClientError.invalidAlias("").localizedDescription
            requestMenuUpdate()
            return Task {}
        }
        lastStartedInstanceID = nil
        return Task { @MainActor in
            do {
                let response = try await starter.start(alias: alias)
                guard let id = response.instanceId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                    throw DaemonClientError.missingInstanceID
                }
                lastStartedInstanceID = id
                aliasErrorMessage = nil
                daemonErrorMessage = nil
                stale = true
                requestMenuUpdate()
                _ = self.refresh()
            } catch {
                lastStartedInstanceID = nil
                aliasErrorMessage = error.localizedDescription
                requestMenuUpdate()
            }
        }
    }

    private func requestMenuUpdate() {
        let snapshot = makeMenuSnapshot()
        syncMetricsWindow(to: snapshot)
        if let rendered = renderedMenuSnapshot,
           snapshot.hasSamePresentation(as: rendered) {
            renderedMenuSnapshot = snapshot
            pendingMenuSnapshot = nil
            deliverPendingAccessibilityAnnouncement()
            return
        }
        guard !isMenuOpen else {
            if let rendered = renderedMenuSnapshot,
               canUpdateLiveEnginePresentation(from: rendered, to: snapshot),
               updateLiveEnginePresentation(to: snapshot) {
                renderedMenuSnapshot = snapshot
                pendingMenuSnapshot = nil
            } else {
                pendingMenuSnapshot = snapshot
            }
            return
        }
        rebuildMenu(snapshot)
        renderedMenuSnapshot = snapshot
        pendingMenuSnapshot = nil
        deliverPendingAccessibilityAnnouncement()
    }

    /// Pushes the latest metrics snapshot to the open metrics window. The
    /// window is not a menu, so it updates on every menu update whatever the
    /// open-menu state is. A disconnected snapshot reports no engines, so the
    /// window moves to its not-connected state.
    private func syncMetricsWindow(to snapshot: MenuSnapshot) {
        guard let metricsWindow = metricsWindowController, metricsWindow.window != nil else { return }
        metricsWindow.update(snapshot: makeMetricsWindowSnapshot())
    }

    private func canUpdateLiveEnginePresentation(from rendered: MenuSnapshot, to snapshot: MenuSnapshot) -> Bool {
        guard rendered.lifecycle == snapshot.lifecycle,
              rendered.lifecycleMessage == snapshot.lifecycleMessage,
              rendered.stale == snapshot.stale,
              rendered.errorMessage == snapshot.errorMessage,
              rendered.lastStartedInstanceID == snapshot.lastStartedInstanceID,
              rendered.isDaemonConnected == snapshot.isDaemonConnected,
              (rendered.runningCount > 0) == (snapshot.runningCount > 0),
              aliasMenuSignatures(rendered.aliases) == aliasMenuSignatures(snapshot.aliases),
              rendered.machineCharts.map(\.label) == snapshot.machineCharts.map(\.label),
              rendered.engines.count == snapshot.engines.count else {
            return false
        }
        return zip(rendered.engines, snapshot.engines).allSatisfy { current, new in
            current.hasSameStructure(as: new)
        }
    }

    private func updateLiveEnginePresentation(to snapshot: MenuSnapshot) -> Bool {
        guard snapshot.isDaemonConnected,
              let enginesItem = menu.items.first(where: { $0.title.hasPrefix("Engines (") }),
              let enginesMenu = enginesItem.submenu else {
            return false
        }
        let machineItems = enginesMenu.items.compactMap { item -> (item: NSMenuItem, metadata: MachineMenuItemMetadata)? in
            guard let metadata = item.representedObject as? MachineMenuItemMetadata else { return nil }
            return (item, metadata)
        }
        let presentationItems = enginesMenu.items.compactMap { item -> (item: NSMenuItem, metadata: EngineMenuItemMetadata)? in
            guard let metadata = item.representedObject as? EngineMenuItemMetadata else { return nil }
            return (item, metadata)
        }
        let expectedMachineItemCount = snapshot.machineCharts.isEmpty ? 0 : 1 + snapshot.machineCharts.count
        let expectedEngineItemCount = snapshot.engines.reduce(0) { count, engine in
            count + 3 + engine.charts.count + engine.metricLines.count
        }
        guard machineItems.count == expectedMachineItemCount,
              presentationItems.count == expectedEngineItemCount else { return false }

        var updates: [() -> Void] = []
        if snapshot.runningCount > 0 {
            guard let statusItem = menu.items.first(where: {
                $0.representedObject as? RunningEngineStatusMenuItemMetadata != nil
            }) else { return false }
            let title = runningEngineStatusTitle(for: snapshot.runningCount)
            updates.append {
                statusItem.title = title
                statusItem.image?.accessibilityDescription = title
            }
        }
        for entry in machineItems {
            guard case .chart(let label) = entry.metadata.kind else { continue }
            guard let row = snapshot.machineCharts.first(where: { $0.label == label }),
                  let chartView = entry.item.view as? MetricChartView else {
                return false
            }
            updates.append {
                entry.item.title = row.label
                chartView.update(with: row)
            }
        }
        for entry in presentationItems {
            let item = entry.item
            let metadata = entry.metadata
            guard snapshot.engines.indices.contains(metadata.engineIndex) else { return false }
            let engine = snapshot.engines[metadata.engineIndex]
            switch metadata.kind {
            case .heading:
                updates.append { item.title = engine.heading }
            case .identity:
                updates.append { item.title = "Identity: \(engine.identity)" }
            case .uptime:
                updates.append { item.title = "Uptime: \(engine.uptime)" }
            case .chart(let label):
                guard let row = engine.charts.first(where: { $0.label == label }),
                      let chartView = item.view as? MetricChartView else {
                    return false
                }
                updates.append {
                    item.title = row.label
                    chartView.update(with: row)
                    item.toolTip = chartView.accessibilitySummary
                    item.setAccessibilityLabel(chartView.accessibilitySummary)
                }
            case .metricLine(let index):
                guard engine.metricLines.indices.contains(index) else { return false }
                let line = engine.metricLines[index]
                updates.append { item.title = line }
            }
        }

        enginesItem.title = "Engines (\(snapshot.runningCount) running)"
        updates.forEach { $0() }
        return true
    }

    func deliverPendingAccessibilityAnnouncement() {
        guard !isMenuOpen else { return }
        guard let snapshot = renderedMenuSnapshot else { return }
        guard hasAnnounceableChange(from: lastAnnouncedMenuSnapshot, to: snapshot) else { return }
        if announceMenuSnapshot(snapshot, previous: lastAnnouncedMenuSnapshot) {
            lastAnnouncedMenuSnapshot = snapshot
        }
    }

    private func announceMenuSnapshot(_ snapshot: MenuSnapshot, previous: MenuSnapshot?) -> Bool {
        var components: [String] = []
        if previous == nil || previous?.isDaemonConnected != snapshot.isDaemonConnected {
            components.append(snapshot.isDaemonConnected ? "Daemon connected." : "Daemon disconnected.")
        }
        if previous?.daemonVersion != snapshot.daemonVersion {
            components.append(snapshot.daemonVersion == nil ? "Daemon version unavailable." : "Daemon version updated.")
        }
        if snapshot.isDaemonConnected,
           previous?.runningCount != snapshot.runningCount {
            components.append(snapshot.runningCount == 1 ? "1 engine running." : "\(snapshot.runningCount) engines running.")
        }
        if let previous,
           snapshot.isDaemonConnected,
           previous.isDaemonConnected,
           metricSignature(previous) != metricSignature(snapshot) {
            components.append("Engine metrics updated.")
        }
        if snapshot.isDaemonConnected,
           let previous,
           previous.stale != snapshot.stale {
            components.append(snapshot.stale ? "Some engine metrics are stale." : "Engine metrics are current.")
        }
        if previous?.errorMessage != snapshot.errorMessage {
            if snapshot.errorMessage != nil {
                components.append("Daemon status needs attention.")
            } else if previous?.errorMessage != nil {
                components.append("Daemon status recovered.")
            }
        }
        if components.isEmpty {
            components.append("Spinloop Desktop status updated.")
        }
        return announce(components.joined(separator: " "))
    }

    private func hasAnnounceableChange(from previous: MenuSnapshot?, to snapshot: MenuSnapshot) -> Bool {
        guard let previous else { return true }
        if previous.isDaemonConnected != snapshot.isDaemonConnected ||
           previous.daemonVersion != snapshot.daemonVersion ||
           previous.errorMessage != snapshot.errorMessage ||
           previous.lifecycle != snapshot.lifecycle ||
           previous.lifecycleMessage != snapshot.lifecycleMessage ||
           previous.lastStartedInstanceID != snapshot.lastStartedInstanceID ||
           aliasMenuSignatures(previous.aliases) != aliasMenuSignatures(snapshot.aliases) {
            return true
        }
        guard snapshot.isDaemonConnected && previous.isDaemonConnected else { return false }
        if previous.runningCount != snapshot.runningCount || previous.stale != snapshot.stale {
            return true
        }
        return announcementSignature(previous) != announcementSignature(snapshot)
    }

    private func announcementSignature(_ snapshot: MenuSnapshot) -> ([EngineAnnouncementSignature], [MetricChartRow]) {
        (
            snapshot.engines.map {
                EngineAnnouncementSignature(
                    heading: $0.heading,
                    identity: $0.identity,
                    charts: $0.charts,
                    metricLines: $0.metricLines,
                    actionID: $0.actionID
                )
            },
            snapshot.machineCharts
        )
    }

    private func metricSignature(_ snapshot: MenuSnapshot) -> ([EngineMetricSignature], [MetricChartRow]) {
        (
            snapshot.engines.map {
                EngineMetricSignature(charts: $0.charts, metricLines: $0.metricLines)
            },
            snapshot.machineCharts
        )
    }

    /// Computes one engine instance's presentation. The menu snapshot and the
    /// engine details window both render from this, so the two surfaces show
    /// the same values.
    private func engineSnapshot(for instance: EngineInstance) -> EngineMenuSnapshot {
        let instanceMetrics = instance.instanceId.flatMap { metrics[$0] }
        let actionID = instance.instanceId.flatMap { id in
            id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : id
        }
        return EngineMenuSnapshot(
            instanceID: instance.instanceId,
            heading: "\(instance.instanceId ?? MenuPresentation.unavailable) — \(MenuPresentation.state(instance))",
            identity: MenuPresentation.identity(instance, instanceMetrics),
            uptime: MenuPresentation.uptime(instance, instanceMetrics),
            charts: MetricChartPresentation.engineRows(instanceMetrics),
            metricLines: MenuPresentation.metricsLines(instanceMetrics),
            actionID: actionID,
            harnessLaunchable: HarnessLaunch.make(instance: instance, metrics: instanceMetrics) != nil
        )
    }

    private func makeMenuSnapshot() -> MenuSnapshot {
        let processState = daemonProcessController.state
        let lifecycle: LifecycleMenuSnapshot
        if usesExplicitHTTPConnection {
            lifecycle = LifecycleMenuSnapshot(
                startVisible: true,
                stopVisible: true,
                startEnabled: false,
                stopEnabled: false
            )
        } else if processState == .idle {
            lifecycle = LifecycleMenuSnapshot(
                startVisible: true,
                stopVisible: false,
                startEnabled: connection != nil,
                stopEnabled: false
            )
        } else {
            lifecycle = LifecycleMenuSnapshot(
                startVisible: false,
                stopVisible: true,
                startEnabled: false,
                stopEnabled: processState == .running || processState == .starting
            )
        }

        let lifecycleMessage: String?
        if usesExplicitHTTPConnection {
            lifecycleMessage = "Using configured daemon URL; local lifecycle controls are disabled"
        } else {
            switch processState {
            case .idle, .running:
                lifecycleMessage = nil
            case .starting:
                lifecycleMessage = "Daemon: starting"
            case .stopping:
                lifecycleMessage = "Daemon: stopping"
            }
        }

        let engineSnapshots = instances.map { engineSnapshot(for: $0) }

        let machineCharts = isDaemonConnected
            ? MetricChartPresentation.machineRows(instances.map { $0.instanceId.flatMap { metrics[$0] } })
            : []

        return MenuSnapshot(
            lifecycle: lifecycle,
            lifecycleMessage: lifecycleMessage,
            daemonVersion: daemonVersion,
            stale: stale,
            errorMessage: errorMessage,
            lastStartedInstanceID: lastStartedInstanceID,
            isDaemonConnected: isDaemonConnected,
            runningCount: runningEngineCount,
            machineCharts: machineCharts,
            engines: isDaemonConnected ? engineSnapshots : [],
            aliases: isDaemonConnected ? aliases : []
        )
    }

    private func rebuildMenu(_ snapshot: MenuSnapshot) {
        menu.removeAllItems()
        if snapshot.runningCount > 0 {
            menu.addItem(runningEnginesItem(runningCount: snapshot.runningCount))
        }
        let showMetrics = NSMenuItem(title: "Show Metrics", action: #selector(showMetricsItem(_:)), keyEquivalent: "")
        showMetrics.target = self
        showMetrics.isEnabled = true
        menu.addItem(showMetrics)
        addSeparator(to: menu)
        if isDaemonConnected {
            let runningCount = runningEngineCount
            let enginesItem = NSMenuItem(title: "Engines (\(runningCount) running)", action: nil, keyEquivalent: "")
            enginesItem.isEnabled = true
            let enginesMenu = NSMenu(title: "Engines")
            enginesMenu.delegate = self
            if !snapshot.machineCharts.isEmpty {
                enginesMenu.addItem(machinePresentationItem(title: "Machine", kind: .heading))
                for row in snapshot.machineCharts {
                    let chartItem = NSMenuItem(title: row.label, action: nil, keyEquivalent: "")
                    chartItem.isEnabled = false
                    chartItem.representedObject = MachineMenuItemMetadata(kind: .chart(label: row.label))
                    let chartView = MetricChartView(
                        frame: NSRect(x: 0, y: 0, width: 360, height: 54),
                        row: row
                    )
                    chartItem.view = chartView
                    chartItem.toolTip = chartView.accessibilitySummary
                    chartItem.setAccessibilityLabel(chartView.accessibilitySummary)
                    enginesMenu.addItem(chartItem)
                }
                addSeparator(to: enginesMenu)
            }
            if instances.isEmpty {
                enginesMenu.addItem(disabledItem("No engine instances"))
            } else {
                for (engineIndex, instance) in instances.enumerated() {
                    let instanceMetrics = instance.instanceId.flatMap { metrics[$0] }
                    enginesMenu.addItem(enginePresentationItem(
                        title: "\(instance.instanceId ?? MenuPresentation.unavailable) — \(MenuPresentation.state(instance))",
                        engineIndex: engineIndex,
                        kind: .heading
                    ))
                    enginesMenu.addItem(enginePresentationItem(
                        title: "Identity: \(MenuPresentation.identity(instance, instanceMetrics))",
                        engineIndex: engineIndex,
                        kind: .identity
                    ))
                    enginesMenu.addItem(enginePresentationItem(
                        title: "Uptime: \(MenuPresentation.uptime(instance, instanceMetrics))",
                        engineIndex: engineIndex,
                        kind: .uptime
                    ))
                    for row in MetricChartPresentation.engineRows(instanceMetrics) {
                        let chartItem = NSMenuItem(title: row.label, action: nil, keyEquivalent: "")
                        chartItem.isEnabled = false
                        chartItem.representedObject = EngineMenuItemMetadata(
                            engineIndex: engineIndex,
                            kind: .chart(label: row.label)
                        )
                        let chartView = MetricChartView(
                            frame: NSRect(x: 0, y: 0, width: 360, height: 54),
                            row: row
                        )
                        chartItem.view = chartView
                        chartItem.isEnabled = false
                        chartItem.toolTip = chartView.accessibilitySummary
                        chartItem.setAccessibilityLabel(chartView.accessibilitySummary)
                        enginesMenu.addItem(chartItem)
                    }
                    for (lineIndex, line) in MenuPresentation.metricsLines(instanceMetrics).enumerated() {
                        enginesMenu.addItem(enginePresentationItem(
                            title: line,
                            engineIndex: engineIndex,
                            kind: .metricLine(index: lineIndex)
                        ))
                    }
                    if let id = instance.instanceId, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if HarnessLaunch.make(instance: instance, metrics: instanceMetrics) != nil {
                            let harness = NSMenuItem(title: "Launch Harness", action: #selector(launchHarnessItem(_:)), keyEquivalent: "")
                            harness.target = self
                            harness.representedObject = id
                            enginesMenu.addItem(harness)
                        }
                        let stop = NSMenuItem(title: "Stop \(id)", action: #selector(stopInstanceItem(_:)), keyEquivalent: "")
                        stop.target = self
                        stop.representedObject = id
                        enginesMenu.addItem(stop)
                        let logs = NSMenuItem(title: "View Logs…", action: #selector(viewLogsItem(_:)), keyEquivalent: "")
                        logs.target = self
                        logs.representedObject = id
                        enginesMenu.addItem(logs)
                    }
                    addSeparator(to: enginesMenu)
                }
            }
            addSeparator(to: enginesMenu)
            let stopAll = NSMenuItem(title: "Stop All Engines…", action: #selector(confirmStopAll), keyEquivalent: "")
            stopAll.target = self
            enginesMenu.addItem(stopAll)
            enginesItem.submenu = enginesMenu
            menu.addItem(enginesItem)

            let aliasesItem = NSMenuItem(title: "Aliases", action: nil, keyEquivalent: "")
            aliasesItem.isEnabled = true
            let aliasesMenu = NSMenu(title: "Aliases")
            aliasesMenu.delegate = self
            if aliases.isEmpty {
                aliasesMenu.addItem(disabledItem("No registered aliases"))
            } else {
                for alias in aliases {
                    if alias.status == "ok" {
                        let start = NSMenuItem(title: "Start \(alias.name)", action: #selector(startAliasItem(_:)), keyEquivalent: "")
                        start.target = self
                        start.representedObject = alias
                        aliasesMenu.addItem(start)
                    } else {
                        aliasesMenu.addItem(disabledItem("\(alias.name) — unavailable"))
                    }
                }
            }
            addSeparator(to: aliasesMenu)
            let reload = NSMenuItem(title: "Reload Aliases", action: #selector(reloadAliasesItem), keyEquivalent: "")
            reload.target = self
            aliasesMenu.addItem(reload)
            aliasesItem.submenu = aliasesMenu
            menu.addItem(aliasesItem)
        }
        addSeparator(to: menu)
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let about = NSMenuItem(title: "About…", action: #selector(showAboutItem), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        addSeparator(to: menu)
        addLifecycleAndStatusItems(to: menu, snapshot: snapshot)
        addSeparator(to: menu)
        let quit = NSMenuItem(title: "Quit Spinloop Desktop", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        attachMenuDelegate(menu)
    }

    private func attachMenuDelegate(_ menu: NSMenu) {
        menu.delegate = self
        for item in menu.items {
            if let submenu = item.submenu {
                attachMenuDelegate(submenu)
            }
        }
    }

    public func menuWillOpen(_ menu: NSMenu) {
        menuOpenState.open(menu)
    }

    public func menuDidClose(_ menu: NSMenu) {
        menuOpenState.close(menu)
    }

    private func addLifecycleAndStatusItems(to menu: NSMenu, snapshot: MenuSnapshot) {
        if snapshot.lifecycle.startVisible {
            let startDaemon = NSMenuItem(title: "Start Spinloop", action: #selector(startSpinloopItem), keyEquivalent: "")
            startDaemon.target = self
            startDaemon.isEnabled = snapshot.lifecycle.startEnabled
            menu.addItem(startDaemon)
        }
        if snapshot.lifecycle.stopVisible {
            let stopDaemon = NSMenuItem(title: "Stop Spinloop", action: #selector(stopSpinloopItem), keyEquivalent: "")
            stopDaemon.target = self
            stopDaemon.isEnabled = snapshot.lifecycle.stopEnabled
            menu.addItem(stopDaemon)
        }
        if let lifecycleMessage = snapshot.lifecycleMessage {
            menu.addItem(disabledItem(lifecycleMessage))
        }
        if stale {
            menu.addItem(disabledItem("Stale data — last refresh failed"))
        }
        if let errorMessage {
            menu.addItem(disabledItem(errorMessage))
        }
        if let lastStartedInstanceID {
            menu.addItem(disabledItem("Started instance: \(lastStartedInstanceID)"))
        }
        if !isDaemonConnected {
            menu.addItem(disabledItem("Not connected to a daemon"))
        }
    }

    private func addSeparator(to menu: NSMenu) {
        guard let lastItem = menu.items.last, !lastItem.isSeparatorItem else { return }
        menu.addItem(NSMenuItem.separator())
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func runningEngineStatusTitle(for runningCount: Int) -> String {
        runningCount == 1 ? "1 engine running" : "\(runningCount) engines running"
    }

    private func runningEnginesItem(runningCount: Int) -> NSMenuItem {
        let title = runningEngineStatusTitle(for: runningCount)
        let item = disabledItem(title)
        item.representedObject = RunningEngineStatusMenuItemMetadata.status
        let configuration = NSImage.SymbolConfiguration(paletteColors: [.systemGreen])
        item.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: title)?
            .withSymbolConfiguration(configuration)
        item.image?.size = NSSize(width: 12, height: 12)
        item.image?.isTemplate = false
        // NSMenuItem.preferredImageVisibility only exists in the macOS 27 SDK,
        // so the package sets it through KVC and keeps building on older SDKs.
        // Raw value 1 is NSMenuItemImageVisibilityVisible (.visible).
        if item.responds(to: NSSelectorFromString("setPreferredImageVisibility:")) {
            item.setValue(1, forKey: "preferredImageVisibility")
        }
        return item
    }

    private func enginePresentationItem(
        title: String,
        engineIndex: Int,
        kind: EngineMenuItemMetadata.Kind
    ) -> NSMenuItem {
        let item = disabledItem(title)
        item.representedObject = EngineMenuItemMetadata(engineIndex: engineIndex, kind: kind)
        return item
    }

    private func machinePresentationItem(title: String, kind: MachineMenuItemMetadata.Kind) -> NSMenuItem {
        let item = disabledItem(title)
        item.representedObject = MachineMenuItemMetadata(kind: kind)
        return item
    }

    @objc private func startSpinloopItem() {
        _ = startSpinloop()
    }

    @objc private func stopSpinloopItem() {
        let alert = NSAlert()
        alert.messageText = "Stop Spinloop daemon?"
        alert.informativeText = "This stops the app-owned daemon and its engines. This cannot be undone."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Stop Spinloop")
        alert.alertStyle = .warning
        guard runAlert(alert) == .alertSecondButtonReturn else { return }
        _ = stopSpinloop(confirmed: true)
    }

    @objc private func startAliasItem(_ sender: NSMenuItem) {
        guard let alias = sender.representedObject as? Alias else { return }
        _ = startAlias(alias)
    }

    @objc private func stopInstanceItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        _ = stopInstance(id)
    }

    @objc private func viewLogsItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        _ = showLogs(id)
    }

    @objc private func showMetricsItem(_ sender: NSMenuItem) {
        showMetrics()
    }

    @objc private func launchHarnessItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        launchHarness(instanceId: id)
    }

    @objc private func confirmStopAll() {
        let alert = NSAlert()
        alert.messageText = "Stop all engines?"
        alert.informativeText = "This stops every engine instance on this daemon. This cannot be undone."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Stop All Engines")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        _ = stopAll(confirmed: true)
    }

    @objc private func reloadAliasesItem() {
        reloadAliases()
    }

    @objc func showSettings() {
        settingsWindowController?.show()
    }

    @objc func showSpinloopSettings() {
        settingsWindowController?.show(destination: .spinloop)
    }

    @objc func showDaemonConnectionSettings() {
        settingsWindowController?.show(destination: .daemonConnection)
    }

    @objc func showAboutItem() {
        _ = showAbout()
    }

    @objc func quit() {
        let runningCount = runningEngineCount
        if runningCount > 0 {
            let alert = NSAlert()
            alert.messageText = "Quit Spinloop Desktop?"
            alert.informativeText = runningCount == 1
                ? "1 engine is running. Quit anyway?"
                : "\(runningCount) engines are running. Quit anyway?"
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit Spinloop Desktop")
            alert.alertStyle = .warning
            guard runAlert(alert) == .alertSecondButtonReturn else { return }
        }
        terminateApplication()
    }
}

public enum AppSettings {
    public static let configDirectoryKey = "spinloop.configDirectory"
    public static let daemonURLKey = "spinloop.daemonURL"
    public static let cliPathKey = "spinloop.cliPath"
    public static let socketPathKey = "spinloop.socketPath"
    public static let terminalProgramKey = "spinloop.terminalProgram"
}

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public let controller: MenuBarController
    private var shutdownTask: Task<Void, Never>?

    public init(controller: MenuBarController? = nil) {
        self.controller = controller ?? MenuBarController()
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installApplicationMenu()
        controller.start()
    }

    func installApplicationMenu() {
        NSApp.mainMenu = ApplicationMenu.make(controller: controller)
    }

    public func applicationDidBecomeActive(_ notification: Notification) {
        controller.deliverPendingAccessibilityAnnouncement()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        controller.stopPolling()
        guard controller.daemonProcessController.state != .idle, shutdownTask == nil else {
            return shutdownTask == nil ? .terminateNow : .terminateLater
        }
        shutdownTask = Task { @MainActor in
            do {
                try await controller.shutdown()
            } catch {
                // The process controller retains ownership if cleanup fails;
                // do not issue an engine stop-all request during app shutdown.
            }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
