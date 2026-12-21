import AppKit
import SpinloopDesktopCore

@MainActor
public final class MenuBarController: NSObject {
    public let defaults: UserDefaults
    public let environment: [String: String]
    public let client: DaemonClient
    public let starter: AliasStarter
    public let pollingIntervalNanoseconds: UInt64
    private let layeredTokenProvider: LayeredDaemonTokenProvider?

    public private(set) var aliases: [Alias] = []
    public private(set) var instances: [EngineInstance] = []
    public private(set) var metrics: [String: EngineMetrics] = [:]
    public private(set) var stale = false
    public private(set) var lastStartedInstanceID: String?
    public var errorMessage: String? {
        let message = [aliasErrorMessage, daemonErrorMessage].compactMap { $0 }.joined(separator: "\n")
        return message.isEmpty ? nil : message
    }
    private var aliasErrorMessage: String?
    private var daemonErrorMessage: String?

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
        daemonTransport: (any HTTPTransport)? = nil
    ) {
        self.defaults = defaults
        self.environment = environment
        self.pollingIntervalNanoseconds = pollingIntervalNanoseconds
        let address = defaults.string(forKey: AppSettings.daemonURLKey)
            ?? environment["SPINLOOP_DAEMON_URL"]
            ?? "http://127.0.0.1:4242"
        let baseURL = URL(string: address) ?? URL(string: "http://127.0.0.1:4242")!
        let initialDirectory = (try? ConfigurationDiscovery.directory(
            explicit: defaults.string(forKey: AppSettings.configDirectoryKey),
            environment: environment
        )) ?? environment["SPINLOOP_CONFIG_DIR"]
            ?? (NSHomeDirectory() as NSString).appendingPathComponent(".config/spinloop")
        let provider = LayeredDaemonTokenProvider(
            environment: environment,
            configDirectory: initialDirectory
        )
        self.layeredTokenProvider = provider
        self.client = client ?? URLSessionDaemonClient(
            baseURL: baseURL,
            tokenProvider: provider,
            transport: daemonTransport ?? URLSessionHTTPTransport()
        )
        self.starter = starter ?? DaemonAliasStarter()
        super.init()
        menu.title = "Spinloop"
    }

    public func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = SpinloopIcon.makeImage()
        item.button?.toolTip = SpinloopIcon.accessibilityName
        item.menu = menu
        statusItem = item
        reloadAliases()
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
        do {
            let directory = try ConfigurationDiscovery.directory(
                explicit: defaults.string(forKey: AppSettings.configDirectoryKey),
                environment: environment
            )
            aliases = try AliasStore.load(directory: directory)
            layeredTokenProvider?.update(configDirectory: directory)
            aliasErrorMessage = nil
        } catch {
            aliases = []
            aliasErrorMessage = error.localizedDescription
        }
        rebuildMenu()
    }

    @discardableResult
    public func refresh() -> Task<Void, Never> {
        refreshTask?.cancel()
        refreshGeneration += 1
        let generation = refreshGeneration
        let task = Task { @MainActor in
            do {
                let freshInstances = try await self.client.listInstances()
                var freshMetrics = self.metrics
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
                self.instances = freshInstances
                self.metrics = freshMetrics
                self.stale = metricsError != nil
                self.daemonErrorMessage = metricsError?.localizedDescription
                self.rebuildMenu()
            } catch {
                guard generation == self.refreshGeneration, !Task.isCancelled else { return }
                self.stale = !self.instances.isEmpty
                self.daemonErrorMessage = error.localizedDescription
                self.rebuildMenu()
            }
        }
        refreshTask = task
        return task
    }

    @discardableResult
    public func stopInstance(_ instanceId: String) -> Task<Void, Never> {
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
    public func startAlias(_ alias: Alias) -> Task<Void, Never> {
        lastStartedInstanceID = nil
        layeredTokenProvider?.select(alias: alias)
        return Task { @MainActor in
            do {
                let cli = try CLIDiscovery.resolve(
                    explicit: defaults.string(forKey: AppSettings.cliPathKey),
                    environment: environment
                )
                let directory = try ConfigurationDiscovery.directory(
                    explicit: defaults.string(forKey: AppSettings.configDirectoryKey),
                    environment: environment
                )
                layeredTokenProvider?.update(configDirectory: directory)
                layeredTokenProvider?.select(alias: alias)
                let response = try await starter.start(
                    alias: alias,
                    cli: cli,
                    configDirectory: directory,
                    daemonURL: clientBaseURL,
                    environment: environment
                )
                guard let id = response.instanceId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                    throw DaemonClientError.invalidResponse("start response did not include an instanceId")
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

    private var clientBaseURL: URL {
        let address = defaults.string(forKey: AppSettings.daemonURLKey)
            ?? environment["SPINLOOP_DAEMON_URL"]
            ?? "http://127.0.0.1:4242"
        return URL(string: address) ?? URL(string: "http://127.0.0.1:4242")!
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        if stale {
            menu.addItem(disabledItem("Stale data — last refresh failed"))
        }
        if let errorMessage {
            menu.addItem(disabledItem(errorMessage))
        }
        if let lastStartedInstanceID {
            menu.addItem(disabledItem("Started instance: \(lastStartedInstanceID)"))
        }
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
                }
                menu.addItem(NSMenuItem.separator())
            }
        }

        menu.addItem(disabledItem("Aliases"))
        if aliases.isEmpty {
            menu.addItem(disabledItem("No registered aliases"))
        } else {
            for alias in aliases {
                let start = NSMenuItem(title: "Start \(alias.name)", action: #selector(startAliasItem(_:)), keyEquivalent: "")
                start.target = self
                start.representedObject = alias
                menu.addItem(start)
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
        let chooseCLI = NSMenuItem(title: "Choose Spinloop CLI…", action: #selector(chooseCLI), keyEquivalent: "")
        chooseCLI.target = self
        menu.addItem(chooseCLI)
        let chooseConfig = NSMenuItem(title: "Choose Config Directory…", action: #selector(chooseConfigDirectory), keyEquivalent: "")
        chooseConfig.target = self
        menu.addItem(chooseConfig)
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

    @objc private func startAliasItem(_ sender: NSMenuItem) {
        guard let alias = sender.representedObject as? Alias else { return }
        _ = startAlias(alias)
    }

    @objc private func stopInstanceItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        _ = stopInstance(id)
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

    @objc private func chooseCLI() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the Spinloop CLI executable"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.path, forKey: AppSettings.cliPathKey)
        reloadAliases()
    }

    @objc private func chooseConfigDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose Spinloop's config directory"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.path, forKey: AppSettings.configDirectoryKey)
        reloadAliases()
        _ = refresh()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

public enum AppSettings {
    public static let cliPathKey = "spinloop.cliPath"
    public static let configDirectoryKey = "spinloop.configDirectory"
    public static let daemonURLKey = "spinloop.daemonURL"
}

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public let controller = MenuBarController()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller.start()
    }
}
