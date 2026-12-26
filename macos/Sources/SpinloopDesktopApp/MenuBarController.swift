import AppKit
import SpinloopDesktopCore

@MainActor
public final class MenuBarController: NSObject {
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

    private var statusItem: NSStatusItem?
    public private(set) var menu = NSMenu()
    private var refreshTask: Task<Void, Never>?
    private var pollingTask: Task<Void, Never>?
    private var refreshGeneration = 0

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
        aboutWindowController: AboutWindowController? = nil
    ) {
        self.defaults = defaults
        self.environment = environment
        self.pollingIntervalNanoseconds = pollingIntervalNanoseconds
        self.logWindowController = logWindowController
        self.settingsWindowController = settingsWindowController
        self.aboutWindowController = aboutWindowController
        self.daemonTransport = daemonTransport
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
                let resolved = try DaemonConnectionResolver.resolve(settings: settings, environment: environment)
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
            self.logWindowController = LogWindowController(client: resolvedClient)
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
                openWindow: settingsWindowOpener
            )
        }
        if self.aboutWindowController == nil {
            self.aboutWindowController = AboutWindowController(client: resolvedClient)
        } else {
            self.aboutWindowController?.updateClient(resolvedClient)
        }
        menu.title = "Spinloop"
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
        isDaemonConnected = false
        daemonVersion = nil
        aliases = []
        instances = []
        metrics = [:]
        logWindowController?.updateClient(newClient)
        aboutWindowController?.updateClient(newClient)
    }

    public func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = SpinloopIcon.makeImage()
        item.button?.toolTip = SpinloopIcon.accessibilityName
        item.menu = menu
        statusItem = item
        refresh()
        startPolling()
    }

    deinit {
        pollingTask?.cancel()
        refreshTask?.cancel()
    }

    public func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        refreshTask?.cancel()
        refreshTask = nil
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
            isDaemonConnected = false
            daemonVersion = nil
            aliases = []
            instances = []
            metrics = [:]
            daemonErrorMessage = configurationError
            stale = false
            rebuildMenu()
            return Task {}
        }
        let task = Task { @MainActor in
            do {
                let ping = try await self.client.ping()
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
                self.isDaemonConnected = true
                self.daemonVersion = ping.version
                self.aliases = freshAliases
                self.instances = freshInstances
                self.metrics = freshMetrics
                self.stale = metricsError != nil
                self.daemonErrorMessage = metricsError?.localizedDescription
                self.rebuildMenu()
            } catch {
                guard generation == self.refreshGeneration, !Task.isCancelled else { return }
                self.isDaemonConnected = false
                self.daemonVersion = nil
                self.aliases = []
                self.instances = []
                self.metrics = [:]
                self.stale = false
                self.daemonErrorMessage = error.localizedDescription
                self.rebuildMenu()
            }
        }
        refreshTask = task
        return task
    }

    private func configurationBlocked() -> Bool {
        guard connectionConfigurationError == nil && isDaemonConnected else {
            daemonErrorMessage = connectionConfigurationError ?? "Not connected to a daemon. Start Spinloop or check Settings."
            rebuildMenu()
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
                    self.rebuildMenu()
                    _ = self.refresh()
                } catch {
                    self.daemonErrorMessage = error.localizedDescription
                    self.rebuildMenu()
                }
            }
        } catch {
            daemonErrorMessage = error.localizedDescription
            rebuildMenu()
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
                    self.rebuildMenu()
                    _ = self.refresh()
                } catch {
                    self.daemonErrorMessage = error.localizedDescription
                    self.rebuildMenu()
                }
            }
        } catch {
            daemonErrorMessage = error.localizedDescription
            rebuildMenu()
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
            rebuildMenu()
            return Task {}
        }
        return aboutWindowController?.show() ?? Task {}
    }

    @discardableResult
    public func startSpinloop() -> Task<Void, Never> {
        Task { @MainActor in
            guard let connection else {
                lifecycleErrorMessage = "Daemon connection is not configured. Open Settings and try again."
                rebuildMenu()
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
                rebuildMenu()
            }
        }
    }

    @discardableResult
    public func stopSpinloop(confirmed: Bool) -> Task<Void, Never> {
        Task { @MainActor in
            do {
                try await daemonProcessController.stop(confirmed: confirmed)
                lifecycleErrorMessage = nil
                _ = refresh()
            } catch {
                lifecycleErrorMessage = error.localizedDescription
                rebuildMenu()
            }
        }
    }

    @discardableResult
    public func startAlias(_ alias: Alias) -> Task<Void, Never> {
        if configurationBlocked() { return Task {} }
        guard alias.status == "ok" else {
            aliasErrorMessage = DaemonClientError.invalidAlias("").localizedDescription
            rebuildMenu()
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
                rebuildMenu()
                _ = self.refresh()
            } catch {
                lastStartedInstanceID = nil
                aliasErrorMessage = error.localizedDescription
                rebuildMenu()
            }
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let startDaemon = NSMenuItem(title: "Start Spinloop", action: #selector(startSpinloopItem), keyEquivalent: "")
        startDaemon.target = self
        startDaemon.isEnabled = connection != nil && daemonProcessController.state == .idle
        menu.addItem(startDaemon)
        let stopDaemon = NSMenuItem(title: "Stop Spinloop", action: #selector(stopSpinloopItem), keyEquivalent: "")
        stopDaemon.target = self
        stopDaemon.isEnabled = daemonProcessController.state == .running || daemonProcessController.state == .starting
        menu.addItem(stopDaemon)
        if daemonProcessController.state != .idle {
            let stateTitle: String
            switch daemonProcessController.state {
            case .idle: stateTitle = "stopped"
            case .starting: stateTitle = "starting"
            case .running: stateTitle = "running"
            case .stopping: stateTitle = "stopping"
            }
            menu.addItem(disabledItem("Daemon: \(stateTitle)"))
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
            let reload = NSMenuItem(title: "Reload Aliases", action: #selector(reloadAliasesItem), keyEquivalent: "")
            reload.target = self
            reload.isEnabled = false
            menu.addItem(reload)
        } else {
            if instances.isEmpty {
                menu.addItem(disabledItem("No engine instances"))
            } else {
                for instance in instances {
                    let instanceMetrics = instance.instanceId.flatMap { metrics[$0] }
                    menu.addItem(disabledItem("\(instance.instanceId ?? MenuPresentation.unavailable) — \(MenuPresentation.state(instance))"))
                    menu.addItem(disabledItem("Identity: \(MenuPresentation.identity(instance, instanceMetrics))"))
                    menu.addItem(disabledItem("Uptime: \(MenuPresentation.uptime(instance, instanceMetrics))"))
                    for line in MenuPresentation.metricsLines(instanceMetrics) {
                        menu.addItem(disabledItem(line))
                    }
                    if let id = instance.instanceId, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let stop = NSMenuItem(title: "Stop \(id)", action: #selector(stopInstanceItem(_:)), keyEquivalent: "")
                        stop.target = self
                        stop.representedObject = id
                        menu.addItem(stop)
                        let logs = NSMenuItem(title: "View Logs…", action: #selector(viewLogsItem(_:)), keyEquivalent: "")
                        logs.target = self
                        logs.representedObject = id
                        menu.addItem(logs)
                    }
                    menu.addItem(NSMenuItem.separator())
                }
            }

            menu.addItem(disabledItem("Aliases"))
            if aliases.isEmpty {
                menu.addItem(disabledItem("No registered aliases"))
            } else {
                for alias in aliases {
                    if alias.status == "ok" {
                        let start = NSMenuItem(title: "Start \(alias.name)", action: #selector(startAliasItem(_:)), keyEquivalent: "")
                        start.target = self
                        start.representedObject = alias
                        menu.addItem(start)
                    } else {
                        menu.addItem(disabledItem("\(alias.name) — unavailable"))
                    }
                }
            }
            menu.addItem(NSMenuItem.separator())
            let stopAll = NSMenuItem(title: "Stop All Engines…", action: #selector(confirmStopAll), keyEquivalent: "")
            stopAll.target = self
            menu.addItem(stopAll)
            menu.addItem(NSMenuItem.separator())
            let reload = NSMenuItem(title: "Reload Aliases", action: #selector(reloadAliasesItem), keyEquivalent: "")
            reload.target = self
            menu.addItem(reload)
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
        guard controller.daemonProcessController.state != .idle, shutdownTask == nil else {
            return shutdownTask == nil ? .terminateNow : .terminateLater
        }
        shutdownTask = Task { @MainActor in
            do {
                try await controller.daemonProcessController.shutdown()
            } catch {
                // The process controller retains ownership if cleanup fails;
                // do not issue an engine stop-all request during app shutdown.
            }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
