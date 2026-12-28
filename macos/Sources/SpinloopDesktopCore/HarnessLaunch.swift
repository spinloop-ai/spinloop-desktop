import Foundation

/// A launchable `harness add` + `harness open` pair built from daemon-reported
/// engine data. The base URL comes from the engine endpoint the daemon
/// reports, so a remote engine is addressed the same way as a local one.
public struct HarnessLaunch: Equatable, Sendable {
    public let provider: String
    public let model: String
    public let baseURL: String
    public let contextSize: Int?

    public init(provider: String, model: String, baseURL: String, contextSize: Int?) {
        self.provider = provider
        self.model = model
        self.baseURL = baseURL
        self.contextSize = contextSize
    }

    /// Returns nil when the instance is not running or lacks an endpoint port
    /// or a model name, so callers hide the command rather than guess.
    public static func make(instance: EngineInstance, metrics: EngineMetrics? = nil) -> HarnessLaunch? {
        guard instance.state.isRunning else { return nil }
        guard let port = instance.engine?.port, port > 0 else { return nil }
        guard let model = firstNonBlank([
            instance.servedName,
            instance.model,
            metrics?.servedName,
            metrics?.modelId
        ]) else { return nil }
        let provider = firstNonBlank([instance.runner, metrics?.runner]) ?? "openai-compatible"
        let contextSize = [instance.contextSize, metrics?.contextSize]
            .compactMap { $0 }
            .first { $0 > 0 }
        guard let baseURL = baseURL(for: instance.engine, port: port) else { return nil }
        guard !provider.containsLineBreak, !model.containsLineBreak, !baseURL.containsLineBreak else {
            return nil
        }
        return HarnessLaunch(
            provider: provider,
            model: model,
            baseURL: baseURL,
            contextSize: contextSize
        )
    }

    /// The shell command typed into the terminal: `harness add` first, and
    /// `harness open` only when `add` succeeds.
    public func command(executable: String) -> String {
        var addArguments = ["harness", "add", "-p", provider, "-m", model, "-u", baseURL]
        if let contextSize {
            addArguments += ["-c", String(contextSize)]
        }
        let add = ([executable] + addArguments).map(Self.shellQuote).joined(separator: " ")
        let open = ([executable, "harness", "open"]).map(Self.shellQuote).joined(separator: " ")
        return "\(add) && \(open)"
    }

    private static func baseURL(for endpoint: EngineEndpoint?, port: Int) -> String? {
        let host = firstNonBlank([endpoint?.host]) ?? "127.0.0.1"
        let path = firstNonBlank([endpoint?.path]) ?? "/v1"
        guard !host.containsLineBreak, !path.containsLineBreak else { return nil }
        let displayHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        return "http://\(displayHost):\(port)\(normalizedPath)"
    }

    private static func firstNonBlank(_ values: [String?]) -> String? {
        values.compactMap { value -> String? in
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }.first
    }

    /// Single-quote quoting: every token is one shell word, and an embedded
    /// quote becomes the standard `'\''` sequence.
    public static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

private extension String {
    var containsLineBreak: Bool { contains("\n") || contains("\r") }
}

/// The terminal used for harness launches. Settings overrides win over
/// environment detection; anything unrecognised falls back to Terminal.app.
public enum TerminalProgram: Equatable, Sendable {
    case terminalApp
    case iTerm2

    public static func parseOverride(_ value: String?) -> TerminalProgramOverride {
        guard let value else { return .auto }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .auto }
        switch trimmed.lowercased() {
        case "terminal", "terminal.app", "apple_terminal", "apple-terminal":
            return .program(.terminalApp)
        case "iterm", "iterm2", "iterm.app", "iterm2.app":
            return .program(.iTerm2)
        default:
            return .invalid("Unknown terminal program \"\(trimmed)\". Use Terminal, iTerm2, or leave blank to auto-detect.")
        }
    }

    /// Resolution order: stored override, then `TERM_PROGRAM`, then
    /// `LC_TERMINAL`, then Terminal.app.
    public static func resolve(override: String?, environment: [String: String]) -> TerminalProgram {
        if case .program(let program) = parseOverride(override) {
            return program
        }
        if let program = detect(environment["TERM_PROGRAM"]) { return program }
        if let program = detect(environment["LC_TERMINAL"]) { return program }
        return .terminalApp
    }

    private static func detect(_ value: String?) -> TerminalProgram? {
        switch value {
        case "iTerm.app", "iTerm2":
            return .iTerm2
        case "Apple_Terminal":
            return .terminalApp
        default:
            return nil
        }
    }
}

/// Outcome of parsing a stored terminal-program override: blank means
/// auto-detect, a recognised name selects a terminal, and anything else is
/// invalid with a message for the Settings window.
public enum TerminalProgramOverride: Equatable, Sendable {
    case auto
    case program(TerminalProgram)
    case invalid(String)
}
