import Foundation

public protocol AliasStarter: Sendable {
    func start(alias: Alias, cli: URL, configDirectory: String, daemonURL: URL) throws
}

/// Starts only the alias explicitly chosen by the user. The process is kept
/// alive for the app lifetime; quitting the app does not implicitly stop it or
/// issue a stop-all request.
public final class ProcessAliasStarter: AliasStarter, @unchecked Sendable {
    private let lock = NSLock()
    private var processes: [Process] = []

    public init() {}

    public func start(alias: Alias, cli: URL, configDirectory: String, daemonURL: URL) throws {
        var environment = ProcessInfo.processInfo.environment
        environment["SPINLOOP_CONFIG_DIR"] = configDirectory
        // Validate alias resolution and the Spinloop file before launching a
        // long-lived process. Dry-run does not start an engine or alter the
        // daemon, and makes CLI/configuration errors visible to the menu.
        _ = try ProcessCLIExecutor().execute(
            executable: cli,
            arguments: ["serve", alias.name, "--dry-run"],
            environment: environment
        )

        let process = Process()
        process.executableURL = cli
        process.arguments = [
            "serve", alias.name,
            "--api",
            "--api-addr", Self.apiAddress(daemonURL)
        ]
        process.environment = environment
        // A GUI process has no useful terminal. Discard child output rather
        // than allowing a full pipe to block an engine; CLI discovery errors
        // are still reported synchronously by Process.run.
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw DiscoveryError.cliFailed(error.localizedDescription)
        }
        lock.lock()
        processes.append(process)
        lock.unlock()
        process.terminationHandler = { [weak self] finished in
            guard let self else { return }
            self.lock.lock()
            self.processes.removeAll { $0 === finished }
            self.lock.unlock()
        }
    }

    private static func apiAddress(_ url: URL) -> String {
        let host = url.host ?? "127.0.0.1"
        let port = url.port ?? (url.scheme == "https" ? 443 : 4242)
        return "\(host):\(port)"
    }
}
