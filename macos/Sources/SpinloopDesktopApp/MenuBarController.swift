import AppKit
import SpinloopDesktopCore

private struct EngineMenuSnapshot: Equatable {
    let heading: String
    let identity: String
    let uptime: String
    let charts: [MetricChartRow]
    let metricLines: [String]
    let actionID: String?
}

private struct LifecycleMenuSnapshot: Equatable {
    let startVisible: Bool
    let stopVisible: Bool
    let startEnabled: Bool
    let stopEnabled: Bool
}

private struct MenuSnapshot: Equatable {
    let lifecycle: LifecycleMenuSnapshot
    let lifecycleMessage: String?
    let stale: Bool
    let errorMessage: String?
    let lastStartedInstanceID: String?
    let isDaemonConnected: Bool
    let runningCount: Int
    let engines: [EngineMenuSnapshot]
    let aliases: [Alias]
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
        let message = [aliasErrorMessage, daemonErrorMessage, lifecycleErrorMessage].compactMap { $0 }.joined(separator: "\n")
        return message.isEmpty ? nil : message
    }
    private var aliasErrorMessage: String?
    private var daemonErrorMessage: String?
    private var lifecycleErrorMessage: String?
    private var connectionConfigurationError: String?
    private let daemonTokenProvider: (any DaemonTokenProviding)?
    private let daemonTransport: (any HTTPTransport)?
    private let windowPresentation: WindowPresentation

    private var statusItem: NSStatusItem?
    public private(set) var menu = NSMenu()
    private var refreshTask: Task<Void, Never>?
    private var pollingTask: Task<Void, Never>?
    private var lifecycleTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private var initialConnectionAttempt = true
    private var renderedMenuSnapshot: MenuSnapshot?
    private var pendingMenuSnapshot: MenuSnapshot?
    private var isMenuOpen = false

    private var usesExplicitHTTPConnection: Bool {
        guard let connection else { return false }
        if case .http = connection.endpoint { return true }
        return false
    }

    public init(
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
        self.defaults = defaults
        self.environment = environment
        self.pollingIntervalNanoseconds = pollingIntervalNanoseconds
        self.logWindowController = logWindowController
        self.settingsWindowController = settingsWindowController
        self.aboutWindowController = aboutWindowController
        self.daemonTransport = daemonTransport
        self.windowPresentation = windowPresentation ?? WindowPresentation()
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
        if self.logWindowController == nil {
            self.logWindowController = LogWindowController(
                client: resolvedClient,
                windowPresentation: self.windowPresentation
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
                windowPresentation: self.windowPresentation
            )
        }
        if self.aboutWindowController == nil {
            self.aboutWindowController = AboutWindowController(
                client: resolvedClient,
                windowPresentation: self.windowPresentation
            )
        } else {
            self.aboutWindowController?.updateClient(resolvedClient)
        }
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

    @discardableResult
    public func showAbout() -> Task<Void, Never> {
        if let configurationError = connectionConfigurationError {
            daemonErrorMessage = configurationError
            requestMenuUpdate()
            return Task {}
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
        if snapshot == renderedMenuSnapshot {
            pendingMenuSnapshot = nil
            return
        }
        guard !isMenuOpen else {
            pendingMenuSnapshot = snapshot
            return
        }
        rebuildMenu(snapshot)
        renderedMenuSnapshot = snapshot
        pendingMenuSnapshot = nil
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
        } else if processState == .idle {
            lifecycleMessage = nil
        } else {
            let stateTitle: String
            switch processState {
            case .idle: stateTitle = "stopped"
            case .starting: stateTitle = "starting"
            case .running: stateTitle = "running"
            case .stopping: stateTitle = "stopping"
            }
            lifecycleMessage = "Daemon: \(stateTitle)"
        }

        let engineSnapshots = instances.map { instance -> EngineMenuSnapshot in
            let instanceMetrics = instance.instanceId.flatMap { metrics[$0] }
            let actionID = instance.instanceId.flatMap { id in
                id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : id
            }
            return EngineMenuSnapshot(
                heading: "\(instance.instanceId ?? MenuPresentation.unavailable) — \(MenuPresentation.state(instance))",
                identity: MenuPresentation.identity(instance, instanceMetrics),
                uptime: MenuPresentation.uptime(instance, instanceMetrics),
                charts: MetricChartPresentation.rows(instanceMetrics),
                metricLines: MenuPresentation.metricsLines(instanceMetrics).filter {
                    !MetricChartPresentation.isResourceMetricLine($0)
                },
                actionID: actionID
            )
        }

        return MenuSnapshot(
            lifecycle: lifecycle,
            lifecycleMessage: lifecycleMessage,
            stale: stale,
            errorMessage: errorMessage,
            lastStartedInstanceID: lastStartedInstanceID,
            isDaemonConnected: isDaemonConnected,
            runningCount: isDaemonConnected ? instances.filter { $0.state.isRunning }.count : 0,
            engines: isDaemonConnected ? engineSnapshots : [],
            aliases: isDaemonConnected ? aliases : []
        )
    }

    private func rebuildMenu(_ snapshot: MenuSnapshot) {
        menu.removeAllItems()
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
        menu.addItem(NSMenuItem.separator())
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
        } else {
            let runningCount = instances.filter { $0.state.isRunning }.count
            let enginesItem = NSMenuItem(title: "Engines (\(runningCount) running)", action: nil, keyEquivalent: "")
            enginesItem.isEnabled = true
            let enginesMenu = NSMenu(title: "Engines")
            if instances.isEmpty {
                enginesMenu.addItem(disabledItem("No engine instances"))
            } else {
                for instance in instances {
                    let instanceMetrics = instance.instanceId.flatMap { metrics[$0] }
                    enginesMenu.addItem(disabledItem("\(instance.instanceId ?? MenuPresentation.unavailable) — \(MenuPresentation.state(instance))"))
                    enginesMenu.addItem(disabledItem("Identity: \(MenuPresentation.identity(instance, instanceMetrics))"))
                    enginesMenu.addItem(disabledItem("Uptime: \(MenuPresentation.uptime(instance, instanceMetrics))"))
                    for row in MetricChartPresentation.rows(instanceMetrics) {
                        let chartItem = NSMenuItem(title: row.label, action: nil, keyEquivalent: "")
                        chartItem.isEnabled = false
                        chartItem.view = MetricChartView(
                            frame: NSRect(x: 0, y: 0, width: 360, height: 54),
                            row: row
                        )
                        enginesMenu.addItem(chartItem)
                    }
                    for line in MenuPresentation.metricsLines(instanceMetrics).filter({ !MetricChartPresentation.isResourceMetricLine($0) }) {
                        enginesMenu.addItem(disabledItem(line))
                    }
                    if let id = instance.instanceId, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let stop = NSMenuItem(title: "Stop \(id)", action: #selector(stopInstanceItem(_:)), keyEquivalent: "")
                        stop.target = self
                        stop.representedObject = id
                        enginesMenu.addItem(stop)
                        let logs = NSMenuItem(title: "View Logs…", action: #selector(viewLogsItem(_:)), keyEquivalent: "")
                        logs.target = self
                        logs.representedObject = id
                        enginesMenu.addItem(logs)
                    }
                    enginesMenu.addItem(NSMenuItem.separator())
                }
            }
            enginesMenu.addItem(NSMenuItem.separator())
            let stopAll = NSMenuItem(title: "Stop All Engines…", action: #selector(confirmStopAll), keyEquivalent: "")
            stopAll.target = self
            enginesMenu.addItem(stopAll)
            enginesItem.submenu = enginesMenu
            menu.addItem(enginesItem)

            let aliasesItem = NSMenuItem(title: "Aliases", action: nil, keyEquivalent: "")
            aliasesItem.isEnabled = true
            let aliasesMenu = NSMenu(title: "Aliases")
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
            aliasesMenu.addItem(NSMenuItem.separator())
            let reload = NSMenuItem(title: "Reload Aliases", action: #selector(reloadAliasesItem), keyEquivalent: "")
            reload.target = self
            aliasesMenu.addItem(reload)
            aliasesItem.submenu = aliasesMenu
            menu.addItem(aliasesItem)
        }
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        let about = NSMenuItem(title: "About…", action: #selector(showAboutItem), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "Quit Spinloop Desktop", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    public func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    public func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        DispatchQueue.main.async { [weak self] in
            self?.requestMenuUpdate()
        }
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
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
        guard alert.runModal() == .alertSecondButtonReturn else { return }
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

    @objc private func showSettings() {
        settingsWindowController?.show()
    }

    @objc private func showAboutItem() {
        _ = showAbout()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

public enum AppSettings {
    public static let configDirectoryKey = "spinloop.configDirectory"
    public static let daemonURLKey = "spinloop.daemonURL"
    public static let cliPathKey = "spinloop.cliPath"
    public static let socketPathKey = "spinloop.socketPath"
}

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public let controller = MenuBarController()
    private var shutdownTask: Task<Void, Never>?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller.start()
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
