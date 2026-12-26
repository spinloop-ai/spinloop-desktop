import Foundation

/// Finds the Spinloop CLI without invoking a shell profile. Explicit paths are
/// validated by `resolve`; `discover` is used only for unset Settings placeholders.
public enum CLIDiscovery {
    public static func resolve(
        configured: String?,
        environment: [String: String],
        home: String? = nil,
        fileManager: FileManager = .default
    ) throws -> String? {
        if let configured = configured?.trimmingCharacters(in: .whitespacesAndNewlines), !configured.isEmpty {
            if configured.contains("/") {
                guard isExecutable(configured, fileManager: fileManager) else {
                    throw DaemonProcessError.cliNotFound
                }
                return configured
            }
            if let resolved = firstExecutable(named: configured, in: environment["PATH"], fileManager: fileManager) {
                return resolved
            }
            throw DaemonProcessError.cliNotFound
        }
        return discover(environment: environment, home: home, fileManager: fileManager)
    }

    public static func discover(
        environment: [String: String],
        home: String? = nil,
        fileManager: FileManager = .default,
        knownLocations: [String]? = nil
    ) -> String? {
        let known = knownLocations ?? [
            "/opt/homebrew/bin/spinloop",
            "/usr/local/bin/spinloop",
            "/usr/bin/spinloop",
            ((home ?? NSHomeDirectory()) as NSString).appendingPathComponent(".local/bin/spinloop")
        ]
        if let known = known.first(where: { isExecutable($0, fileManager: fileManager) }) {
            return known
        }
        return firstExecutable(named: "spinloop", in: environment["PATH"], fileManager: fileManager)
    }

    private static func firstExecutable(
        named name: String,
        in pathValue: String?,
        fileManager: FileManager
    ) -> String? {
        guard let pathValue else { return nil }
        for directory in pathValue.split(separator: ":", omittingEmptySubsequences: false) {
            let candidate = (directory as NSString).appendingPathComponent(name)
            if isExecutable(candidate, fileManager: fileManager) {
                return candidate
            }
        }
        return nil
    }

    private static func isExecutable(_ path: String, fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              fileManager.isExecutableFile(atPath: path) else {
            return false
        }
        return true
    }
}
