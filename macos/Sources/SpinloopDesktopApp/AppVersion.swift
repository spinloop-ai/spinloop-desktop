import Foundation

public enum AppVersion {
    /// The user-visible version stored in the application bundle. Missing or
    /// blank development metadata is presented as a development build.
    public static func current(bundle: Bundle = .main) -> String {
        current(version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    public static func current(version: String?) -> String {
        guard let value = version else { return "dev" }
        let version = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return version.isEmpty ? "dev" : version
    }
}
