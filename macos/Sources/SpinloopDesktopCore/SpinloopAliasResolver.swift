import Foundation

/// The validated deploy request and the exact environment snapshot used to
/// derive it, including the layered daemon authentication token.
public struct AliasResolution: Sendable {
    public let request: StartRequest
    public let environment: [String: String]

    public init(request: StartRequest, environment: [String: String]) {
        self.request = request
        self.environment = environment
    }
}

public protocol AliasResolving: Sendable {
    func resolve(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        environment: [String: String]
    ) async throws -> StartRequest

    func resolveWithEnvironment(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        environment: [String: String]
    ) async throws -> AliasResolution
}

public extension AliasResolving {
    /// Existing resolvers retain their original API. The production resolver
    /// overrides this to return the same layered environment used for dry-run.
    func resolveWithEnvironment(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        environment: [String: String]
    ) async throws -> AliasResolution {
        let request = try await resolve(
            alias: alias,
            cli: cli,
            configDirectory: configDirectory,
            environment: environment
        )
        return AliasResolution(request: request, environment: environment)
    }
}

/// Resolves a registered alias to the complete deploy config required by the
/// multi-engine daemon. The CLI remains the authority for alias lookup and for
/// validating the Spinloop/preset; this type turns that validated source into
/// the runner-neutral StartRequest shape used by `/v1/start`.
public struct SpinloopAliasResolver: AliasResolving {
    private let executor: any CLIExecutor
    private let session: URLSession

    public init(
        executor: any CLIExecutor = ProcessCLIExecutor(),
        session: URLSession = .shared
    ) {
        self.executor = executor
        self.session = session
    }

    public func resolve(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        environment: [String: String]
    ) async throws -> StartRequest {
        let resolution = try await resolveWithEnvironment(
            alias: alias,
            cli: cli,
            configDirectory: configDirectory,
            environment: environment
        )
        return resolution.request
    }

    public func resolveWithEnvironment(
        alias: Alias,
        cli: URL,
        configDirectory: String,
        environment: [String: String]
    ) async throws -> AliasResolution {
        // Load every input before either path uses it. In particular, the
        // preset is loaded here rather than being fetched again after the CLI
        // has validated a potentially different file.
        let initial: AliasResolutionContext
        do {
            initial = try await loadContext(
                alias: alias,
                configDirectory: configDirectory,
                environment: environment,
                includePreset: true
            )
        } catch {
            throw Self.resolutionError(error)
        }

        // Derivation is deliberately completed before CLI execution. This makes
        // credential rejection fail closed before even the dry-run process is
        // started, and gives us a request derived from the preloaded preset.
        let request: StartRequest
        do {
            try CredentialPolicy.validateEnvironment(context: initial)
            request = try await DeployConfigDerivation(
                selection: initial.selection,
                source: initial.source,
                presetSource: initial.preset,
                variables: initial.variables,
                session: session
            ).makeRequest()
        } catch {
            throw Self.resolutionError(error)
        }

        // Never invoke the CLI with alias.name: that makes the CLI independently
        // resolve the registry and the source a second time. An absolute local
        // path or explicit URL is the reference for this exact loaded source.
        let result: CLIResult
        do {
            result = try await executor.execute(
                executable: cli,
                arguments: ["serve", initial.source.cliReference, "--dry-run"],
                environment: initial.variables
            )
        } catch {
            if let failure = error as? CLIProcessFailure {
                throw DiscoveryError.cliFailed("\(failure.reason); CLI output was withheld")
            }
            // Do not rethrow an executor's message: it may contain arbitrary
            // stdout/stderr even when no credential key is recognisable.
            throw DiscoveryError.cliFailed("CLI dry run failed; output was withheld")
        }
        guard result.status == 0 else {
            throw DiscoveryError.cliFailed("exit status \(result.status); CLI output was withheld")
        }

        do {
            // The CLI reads the explicit reference itself. Reload the registry,
            // source, preset, and adjacent .env afterwards and require identical
            // content before using the precomputed request. A change therefore
            // fails closed instead of validating one deployment and sending
            // another. No secret-bearing snapshot is written to disk.
            try await verifyUnchanged(
                initial,
                alias: alias,
                configDirectory: configDirectory,
                environment: environment
            )
        } catch {
            throw DiscoveryError.aliasResolutionFailed(
                "alias source or preset changed during CLI validation; retry the start"
            )
        }
        return AliasResolution(request: request, environment: initial.variables)
    }

    /// Resolves only the layered environment, without running the CLI or
    /// deriving an engine request. The long-lived daemon client uses this for
    /// list/metrics/stop authentication as well as alias start.
    public func resolveEnvironment(
        alias: Alias,
        configDirectory: String,
        environment: [String: String]
    ) async throws -> [String: String] {
        do {
            let context = try await loadContext(
                alias: alias,
                configDirectory: configDirectory,
                environment: environment,
                includePreset: false
            )
            // The token provider must not bypass the policy used by alias start.
            // No preset is fetched on this path, but every independent layer is
            // checked before the caller can make a daemon request.
            try CredentialPolicy.validateEnvironment(context: context)
            try CredentialPolicy.validateDeploymentIndependent(context: context)
            return context.variables
        } catch {
            throw Self.resolutionError(error)
        }
    }

    /// Validates a process-only environment for clients that have no alias from
    /// which to load `.env` or `ENV` layers.
    public func validateProcessEnvironment(_ environment: [String: String]) throws {
        try CredentialPolicy.validateEnvironmentLayer(environment)
    }

    private static func resolutionError(_ error: Error) -> DiscoveryError {
        if let failure = error as? ResolutionFailure {
            return .aliasResolutionFailed(failure.errorDescription ?? "the resolved configuration is invalid")
        }
        if let discovery = error as? DiscoveryError {
            return .aliasResolutionFailed(discovery.errorDescription ?? "the resolved configuration is unavailable")
        }
        // URLSession, file, and decoder errors are not safe UI text: they can
        // contain a URL, path, or arbitrary response content.
        return .aliasResolutionFailed("the resolved configuration could not be read")
    }

    private func verifyUnchanged(
        _ initial: AliasResolutionContext,
        alias: Alias,
        configDirectory: String,
        environment: [String: String]
    ) async throws {
        let current = try await loadContext(
            alias: alias,
            configDirectory: configDirectory,
            environment: environment,
            includePreset: true
        )
        guard current.reference == initial.reference,
              sameSource(current.source, initial.source),
              sameSource(current.preset, initial.preset),
              sameSource(current.dotEnv, initial.dotEnv) else {
            throw ResolutionFailure.invalid("alias inputs changed during CLI validation")
        }
    }

    private func sameSource(_ lhs: ResolvedSource?, _ rhs: ResolvedSource?) -> Bool {
        if lhs == nil || rhs == nil { return lhs == nil && rhs == nil }
        return lhs!.location.absoluteString == rhs!.location.absoluteString && lhs!.text == rhs!.text
    }

    private func loadContext(
        alias: Alias,
        configDirectory: String,
        environment: [String: String],
        includePreset: Bool
    ) async throws -> AliasResolutionContext {
        let registered = try AliasStore.load(directory: configDirectory)
            .first { $0.name == alias.name }
        guard let registered else {
            throw ResolutionFailure.invalid("alias \"\(alias.name)\" is not registered")
        }
        let source = try await SourceLoader(session: session).loadAlias(
            reference: registered.reference,
            configDirectory: configDirectory
        )
        let selection = try SpinloopSelection.parse(source.text)
        var variables = environment
        // The explicit app/launchd directory is a machine-local override. Use
        // it for both alias lookup and $SPINLOOP_CONFIG_DIR expansion.
        variables["SPINLOOP_CONFIG_DIR"] = configDirectory
        var dotEnvValues: [String: String] = [:]
        var dotEnvSnapshot: ResolvedSource?
        if source.location.isFileURL {
            let dotEnvURL = source.location.deletingLastPathComponent().appendingPathComponent(".env")
            if FileManager.default.fileExists(atPath: dotEnvURL.path) {
                let data = try Data(contentsOf: dotEnvURL)
                guard let contents = String(data: data, encoding: .utf8) else {
                    throw ResolutionFailure.invalid("adjacent .env is not UTF-8")
                }
                dotEnvSnapshot = ResolvedSource(text: contents, location: dotEnvURL)
                // Match Spinloop's ParseEnvFile: whitespace and surrounding
                // double quotes are stripped, blank/empty entries are skipped,
                // and the last repeated key wins. `export` is not special syntax.
                for line in contents.split(separator: "\n", omittingEmptySubsequences: false) {
                    let text = line.trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty, !text.hasPrefix("#") else { continue }
                    guard let separator = text.firstIndex(of: "=") else { continue }
                    let key = String(text[..<separator]).trimmingCharacters(in: .whitespaces)
                    var value = String(text[text.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
                    value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    guard !key.isEmpty, !value.isEmpty else { continue }
                    dotEnvValues[key] = value
                }
                // .env fills gaps only. A non-empty process environment value
                // wins; Spinloop ENV instructions are applied below and override
                // both sources.
                for (key, value) in dotEnvValues where variables[key] == nil || variables[key] == "" {
                    variables[key] = value
                }
            }
        }
        for item in selection.environment {
            // Keep the explicit directory authoritative even when an ENV line
            // mentions or attempts to replace SPINLOOP_CONFIG_DIR.
            variables["SPINLOOP_CONFIG_DIR"] = configDirectory
            variables[item.key] = try CredentialPolicy.expand(
                item.value,
                variables: variables,
                location: CredentialPolicy.environmentLocation(item.key),
                daemonAuthorization: item.key == CredentialPolicy.daemonToken
            )
        }
        variables["SPINLOOP_CONFIG_DIR"] = configDirectory

        var expandedSelection = selection
        try expandedSelection.expandReferences(using: variables)
        var presetSnapshot: ResolvedSource?
        if includePreset {
            // Reject every preset-independent credential and token-reference
            // problem before resolving or fetching a preset.
            let preliminary = AliasResolutionContext(
                reference: registered.reference,
                source: source,
                selection: expandedSelection,
                variables: variables,
                processEnvironment: environment,
                dotEnvValues: dotEnvValues,
                dotEnv: dotEnvSnapshot,
                preset: nil
            )
            try CredentialPolicy.validateEnvironment(context: preliminary)
            try CredentialPolicy.validateDeploymentIndependent(context: preliminary)
            let derivation = DeployConfigDerivation(
                selection: expandedSelection,
                source: source,
                presetSource: nil,
                variables: variables,
                session: session
            )
            if let location = try derivation.resolvedPresetLocation() {
                presetSnapshot = try await SourceLoader(session: session).load(location: location)
            }
        }
        return AliasResolutionContext(
            reference: registered.reference,
            source: source,
            selection: expandedSelection,
            variables: variables,
            processEnvironment: environment,
            dotEnvValues: dotEnvValues,
            dotEnv: dotEnvSnapshot,
            preset: presetSnapshot
        )
    }
}

private struct ResolvedSource {
    let text: String
    let location: URL

    var cliReference: String {
        location.isFileURL ? location.path : location.absoluteString
    }
}

private struct AliasResolutionContext {
    let reference: String
    let source: ResolvedSource
    var selection: SpinloopSelection
    let variables: [String: String]
    let processEnvironment: [String: String]
    let dotEnvValues: [String: String]
    let dotEnv: ResolvedSource?
    let preset: ResolvedSource?
}

private struct SourceLoader {
    let session: URLSession

    func loadAlias(reference: String, configDirectory: String) async throws -> ResolvedSource {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ResolutionFailure.invalid("the alias has an empty Spinloop reference")
        }
        if let scheme = URLComponents(string: trimmed)?.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            var components = URLComponents(string: trimmed)!
            if components.path.hasSuffix("/") {
                components.path += "Spinloop"
            }
            guard let url = components.url else {
                throw ResolutionFailure.invalid("invalid Spinloop URL")
            }
            guard components.user == nil, components.password == nil else {
                throw ResolutionFailure.invalid("Spinloop URL credentials are not supported")
            }
            return try await load(location: url)
        }

        let path: String
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            path = (trimmed as NSString).expandingTildeInPath
        } else {
            // Spinloop stores aliases as absolute paths, but a hand-edited
            // relative reference is resolved by the CLI against its cwd. Match
            // that rule rather than silently rebasing it onto config.json.
            path = (FileManager.default.currentDirectoryPath as NSString).appendingPathComponent(trimmed)
        }
        _ = configDirectory // retained in the signature for call-site symmetry
        var url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            url.appendPathComponent("Spinloop")
        }
        return try await load(location: url)
    }

    func load(location: URL) async throws -> ResolvedSource {
        if location.isFileURL {
            do {
                let data = try Data(contentsOf: location)
                guard let text = String(data: data, encoding: .utf8) else {
                    throw ResolutionFailure.invalid("local Spinloop source is not UTF-8")
                }
                return ResolvedSource(text: text, location: location)
            } catch let error as ResolutionFailure {
                throw error
            } catch {
                throw ResolutionFailure.invalid("cannot read local Spinloop source")
            }
        }
        let (data, response) = try await session.data(from: location)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw ResolutionFailure.invalid("cannot fetch remote Spinloop source (HTTP \(status))")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ResolutionFailure.invalid("remote Spinloop source is not UTF-8")
        }
        return ResolvedSource(text: text, location: location)
    }
}

private enum ResolutionFailure: Error, LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

private struct SpinloopSelection {
    var provider = ""
    var model = ""
    var alias = ""
    var context = ""
    var parallel = ""
    var preset = ""
    var baseURL = ""
    var parameters: [(key: String, value: String)] = []
    var environment: [(key: String, value: String)] = []

    static func parse(_ text: String) throws -> SpinloopSelection {
        var selection = SpinloopSelection()
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let raw = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            let text = stripComment(raw)
            guard !text.isEmpty else { continue }
            let fields = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let keyword = fields.first else { continue }
            let rawKeyword = keyword.uppercased()
            let upper = ["BASE-URL": "BASEURL", "BASE_URL": "BASEURL", "URL": "BASEURL"][rawKeyword] ?? rawKeyword
            let allowed = ["PROVIDER", "MODEL", "ALIAS", "CONTEXT", "OUTPUT", "PARALLEL", "BASEURL", "PRESET", "PARAM", "ENV"]
            guard allowed.contains(upper) else {
                throw ResolutionFailure.invalid("line \(index + 1): unknown Spinloop keyword")
            }
            if upper == "PARAM" || upper == "ENV" {
                guard let remainder = remainder(after: keyword, in: text) else {
                    throw ResolutionFailure.invalid("line \(index + 1): \(upper) needs a value")
                }
                if upper == "PARAM" {
                    let parts = remainder.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                    let key = parts[0].trimmingCharacters(in: .whitespaces)
                    guard !key.isEmpty, !key.contains(" "), !key.contains("\t") else {
                        throw ResolutionFailure.invalid("line \(index + 1): PARAM needs a non-empty key")
                    }
                    let value = parts.count == 2 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                    selection.parameters.append((key, value))
                } else {
                    guard let separator = remainder.firstIndex(of: "=") else {
                        throw ResolutionFailure.invalid("line \(index + 1): ENV needs KEY=VALUE")
                    }
                    let key = String(remainder[..<separator]).trimmingCharacters(in: .whitespaces)
                    guard !key.isEmpty else {
                        throw ResolutionFailure.invalid("line \(index + 1): ENV needs a non-empty key")
                    }
                    selection.environment.append((key, String(remainder[remainder.index(after: separator)...])))
                }
                continue
            }
            guard fields.count == 2 else {
                throw ResolutionFailure.invalid("line \(index + 1): \(upper) takes one value")
            }
            let value = fields[1]
            switch upper {
            case "PROVIDER": selection.provider = value
            case "MODEL": selection.model = value
            case "ALIAS": selection.alias = value
            case "CONTEXT": selection.context = value
            case "PARALLEL": selection.parallel = value
            case "BASEURL": selection.baseURL = value
            case "PRESET": selection.preset = value
            case "OUTPUT": break // OUTPUT is harness-only and is not a daemon deploy field.
            default: break
            }
        }
        guard !selection.provider.isEmpty else {
            throw ResolutionFailure.invalid("Spinloop has no PROVIDER")
        }
        return selection
    }

    mutating func expandReferences(using variables: [String: String]) throws {
        provider = try CredentialPolicy.expand(provider, variables: variables, location: "PROVIDER")
        model = try CredentialPolicy.expand(model, variables: variables, location: "MODEL")
        alias = try CredentialPolicy.expand(alias, variables: variables, location: "ALIAS")
        context = try CredentialPolicy.expand(context, variables: variables, location: "CONTEXT")
        parallel = try CredentialPolicy.expand(parallel, variables: variables, location: "PARALLEL")
        preset = try CredentialPolicy.expand(preset, variables: variables, location: "PRESET")
        baseURL = try CredentialPolicy.expand(baseURL, variables: variables, location: "BASEURL")
        parameters = try parameters.map { parameter in
            let value = try CredentialPolicy.expand(
                parameter.value,
                variables: variables,
                location: "PARAM"
            )
            return (key: parameter.key, value: value)
        }
    }

    private static func stripComment(_ text: String) -> String {
        let characters = Array(text)
        for index in characters.indices where characters[index] == "#" && (index == 0 || characters[index - 1] == " " || characters[index - 1] == "\t") {
            return String(characters[..<index]).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    private static func remainder(after keyword: String, in text: String) -> String? {
        guard let range = text.range(of: keyword) else { return nil }
        let end = range.upperBound
        guard end < text.endIndex, text[end] == " " || text[end] == "\t" else { return nil }
        return String(text[end...]).trimmingCharacters(in: .whitespaces)
    }
}

private enum EnvironmentReferences {
    static func expand(
        _ value: String,
        variables: [String: String],
        location: String = "value",
        forbiddenVariables: Set<String> = []
    ) throws -> String {
        let characters = Array(value)
        var output = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "$" else {
                output.append(characters[index])
                index += 1
                continue
            }
            if index + 1 < characters.count, characters[index + 1] == "$" {
                output.append("$")
                index += 2
                continue
            }
            if index + 1 < characters.count, characters[index + 1] == "{" {
                guard let close = characters[index...].firstIndex(of: "}") else {
                    throw ResolutionFailure.invalid("unterminated environment reference in \(location)")
                }
                let inner = String(characters[(index + 2)..<close])
                let parts = inner.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                let name: String
                let fallback: String
                if parts.count == 2 {
                    guard parts[1].hasPrefix("-") else {
                        throw ResolutionFailure.invalid("unsupported environment reference in \(location)")
                    }
                    name = parts[0]
                    fallback = String(parts[1].dropFirst())
                } else {
                    name = inner
                    fallback = ""
                }
                guard isValidName(name) else {
                    throw ResolutionFailure.invalid("invalid environment reference in \(location)")
                }
                if forbiddenVariables.contains(name) {
                    throw ResolutionFailure.invalid("daemon Authorization token cannot be used in \(location)")
                }
                if let variable = variables[name], !variable.isEmpty {
                    output += variable
                } else {
                    output += fallback
                }
                index = close + 1
                continue
            }
            if index + 1 < characters.count, isNameStart(characters[index + 1]) {
                var end = index + 1
                while end < characters.count, isNameCharacter(characters[end]) { end += 1 }
                let name = String(characters[(index + 1)..<end])
                if forbiddenVariables.contains(name) {
                    throw ResolutionFailure.invalid("daemon Authorization token cannot be used in \(location)")
                }
                output += variables[name] ?? ""
                index = end
                continue
            }
            output.append("$")
            index += 1
        }
        return output
    }

    private static func isValidName(_ name: String) -> Bool {
        guard let first = name.first, isNameStart(first) else { return false }
        return name.dropFirst().allSatisfy(isNameCharacter)
    }

    private static func isNameStart(_ character: Character) -> Bool {
        character == "_" || character.isLetter
    }

    private static func isNameCharacter(_ character: Character) -> Bool {
        isNameStart(character) || character.isNumber
    }
}

private struct PresetParameter {
    let key: String
    let value: String
}

private struct PresetDocument {
    var global: [PresetParameter] = []
    var sections: [(name: String, parameters: [PresetParameter])] = []

    static func parse(_ text: String) throws -> PresetDocument {
        var document = PresetDocument()
        var current: Int?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let raw = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            let text = stripComment(raw)
            guard !text.isEmpty else { continue }
            if text.hasPrefix("[") {
                guard text.hasSuffix("]") else {
                    throw ResolutionFailure.invalid("malformed preset section header")
                }
                let name = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { throw ResolutionFailure.invalid("preset has an empty section name") }
                if name.lowercased() == "*" || name.lowercased() == "global" {
                    current = nil
                } else {
                    document.sections.append((name, []))
                    current = document.sections.count - 1
                }
                continue
            }
            guard let separator = text.firstIndex(where: { $0 == "=" || $0 == ":" }) else {
                throw ResolutionFailure.invalid("expected preset key = value in preset")
            }
            let key = String(text[..<separator]).trimmingCharacters(in: .whitespaces)
            let value = String(text[text.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { throw ResolutionFailure.invalid("preset has an empty key") }
            let parameter = PresetParameter(key: key, value: value)
            if let current {
                document.sections[current].parameters.append(parameter)
            } else {
                document.global.append(parameter)
            }
        }
        return document
    }

    func select(_ alias: String) throws -> [PresetParameter] {
        guard !sections.isEmpty else { throw ResolutionFailure.invalid("preset defines no model sections") }
        if !alias.isEmpty, let section = sections.first(where: { $0.name.caseInsensitiveCompare(alias) == .orderedSame }) {
            return section.parameters
        }
        if sections.count == 1 { return sections[0].parameters }
        if alias.isEmpty {
            throw ResolutionFailure.invalid("preset defines \(sections.count) models; set ALIAS to choose one")
        }
        throw ResolutionFailure.invalid("preset has no matching model section; set ALIAS to a defined section")
    }

    private static func stripComment(_ text: String) -> String {
        let characters = Array(text)
        for index in characters.indices where (characters[index] == "#" || characters[index] == ";") && (index == 0 || characters[index - 1] == " " || characters[index - 1] == "\t") {
            return String(characters[..<index]).trimmingCharacters(in: .whitespaces)
        }
        return text
    }
}

/// One fail-closed policy for every configuration layer. Spinloop can use
/// environment credentials in its local process, but the daemon StartRequest has
/// no environment channel. The only environment credential the app can represent
/// is SPINLOOP_API_TOKEN for daemon Authorization. Literal engine api-key and
/// api-key-file parameters retain their explicit, runner-checked mapping below.
private enum CredentialPolicy {
    static let daemonToken = "SPINLOOP_API_TOKEN"

    enum ParameterCredential {
        case engineAPIKey
        case engineAPIKeyFile
        case huggingFace
        case unsupported
    }

    /// The single expansion boundary for deployment values. Daemon
    /// Authorization is the only context in which SPINLOOP_API_TOKEN may be
    /// referenced; all other expansion rejects direct and indirect references.
    static func expand(
        _ value: String,
        variables: [String: String],
        location: String,
        daemonAuthorization: Bool = false
    ) throws -> String {
        let expanded = try EnvironmentReferences.expand(
            value,
            variables: variables,
            location: location,
            forbiddenVariables: daemonAuthorization ? [] : [daemonToken]
        )
        if !daemonAuthorization {
            try validateNoDaemonTokenReferences(expanded, location: location)
        }
        return expanded
    }

    static func validateNoDaemonTokenReferences(_ value: String, location: String) throws {
        let characters = Array(value)
        var index = 0
        while index < characters.count {
            guard characters[index] == "$" else {
                index += 1
                continue
            }
            if index + 1 < characters.count, characters[index + 1] == "{" {
                guard let close = characters[index...].firstIndex(of: "}") else {
                    index += 1
                    continue
                }
                let inner = String(characters[(index + 2)..<close])
                let name = inner.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)[0]
                if name == daemonToken {
                    throw daemonTokenReferenceError(location: location)
                }
                index = close + 1
                continue
            }
            if index + 1 < characters.count, isNameStart(characters[index + 1]) {
                var end = index + 1
                while end < characters.count, isNameCharacter(characters[end]) { end += 1 }
                let name = String(characters[(index + 1)..<end])
                if name == daemonToken {
                    throw daemonTokenReferenceError(location: location)
                }
                index = end
                continue
            }
            // Do not skip $$: an escaped reference can be produced by an
            // earlier expansion and is still unsafe in a deployment field.
            index += 1
        }
    }

    static func validateEnvironmentLayer(_ layer: [String: String]) throws {
        try validateLayer(layer)
    }

    static func validateEnvironment(context: AliasResolutionContext) throws {
        try validateLayer(context.processEnvironment)
        try validateLayer(context.dotEnvValues)
        for item in context.selection.environment {
            // Explicit credential names fail even when an ENV instruction tries
            // to clear them, preventing a lower-layer secret being hidden.
            if isHuggingFaceCredential(item.key) || isEngineEnvironmentCredential(item.key) {
                try rejectEnvironmentCredential(item.key)
            }
            try validateLayer([item.key: item.value])
        }
    }

    /// Validates everything that does not require reading a preset. This runs
    /// before presetLocation/loading and before the token provider returns any
    /// environment to a daemon client.
    static func validateDeploymentIndependent(context: AliasResolutionContext) throws {
        var hasAPIKey = false
        var hasAPIKeyFile = false
        for parameter in context.selection.parameters {
            let presetParameter = PresetParameter(key: parameter.key, value: parameter.value)
            let credential = try validateParameterForRunner(presetParameter, runner: context.selection.provider)
            if credential == .engineAPIKey { hasAPIKey = true }
            if credential == .engineAPIKeyFile { hasAPIKeyFile = true }
            try validateNoDaemonTokenReferences(parameter.value, location: "PARAM")
        }
        try validateCredentialConflict(hasAPIKey: hasAPIKey, hasAPIKeyFile: hasAPIKeyFile)
        for (value, location) in [
            (context.selection.provider, "PROVIDER"),
            (context.selection.model, "MODEL"),
            (context.selection.alias, "ALIAS"),
            (context.selection.context, "CONTEXT"),
            (context.selection.parallel, "PARALLEL"),
            (context.selection.preset, "PRESET"),
            (context.selection.baseURL, "BASEURL")
        ] {
            try validateNoDaemonTokenReferences(value, location: location)
        }
        try validateURLCredentials(context.selection.baseURL, assumeScheme: true, location: "BASEURL")
        try validateURLCredentials(context.selection.preset, assumeScheme: false, location: "PRESET")
    }

    @discardableResult
    static func validateParameter(_ parameter: PresetParameter) throws -> ParameterCredential? {
        let credential = classifyParameter(parameter.key)
        switch credential {
        case .huggingFace:
            throw huggingFaceError()
        case .unsupported:
            throw ResolutionFailure.invalid(
                "credential parameter cannot be represented safely for daemon deployment; use a supported engine api-key parameter"
            )
        case .engineAPIKey, .engineAPIKeyFile, nil:
            break
        }
        return credential
    }

    @discardableResult
    static func validateParameterForRunner(_ parameter: PresetParameter, runner: String) throws -> ParameterCredential? {
        let credential = try validateParameter(parameter)
        let value = parameter.value.trimmingCharacters(in: .whitespaces)
        switch credential {
        case .engineAPIKey:
            guard !value.isEmpty else {
                throw ResolutionFailure.invalid("api-key has no value; provide a key through the daemon's supported credential mechanism")
            }
            guard supportsDaemonKeyFile(runner) else {
                throw ResolutionFailure.invalid("api-key cannot be represented safely for runner \(runnerDescription(runner)); use a runner with daemon key-file support")
            }
        case .engineAPIKeyFile:
            guard !value.isEmpty else {
                throw ResolutionFailure.invalid("api-key-file has an empty path")
            }
            guard supportsDaemonKeyFile(runner) else {
                throw ResolutionFailure.invalid("api-key-file cannot be represented safely for runner \(runnerDescription(runner)); use a runner with daemon key-file support")
            }
        case .huggingFace, .unsupported, nil:
            break
        }
        return credential
    }

    static func validateCredentialConflict(hasAPIKey: Bool, hasAPIKeyFile: Bool) throws {
        if hasAPIKey && hasAPIKeyFile {
            throw ResolutionFailure.invalid("api-key and api-key-file are both set; choose exactly one credential mechanism")
        }
    }

    static func supportsDaemonKeyFile(_ runner: String) -> Bool {
        runner == "llamacpp" || runner == "mtplx"
    }

    private static func runnerDescription(_ runner: String) -> String {
        ["llamacpp", "vllm", "mtplx"].contains(runner) ? runner : "unsupported"
    }

    /// Canonical credential names are shared by policy, layer merging, and
    /// flag rendering. This covers hyphen, underscore, camelCase, and compact
    /// spellings rather than relying on the runner's flag alias table.
    static func canonicalParameterKey(_ key: String) -> String? {
        switch compact(key) {
        case "APIKEY": return "api-key"
        case "APIKEYFILE": return "api-key-file"
        case "HFTOKEN", "HFT", "HUGGINGFACEHUBTOKEN": return "hf-token"
        default: return nil
        }
    }

    static func environmentLocation(_ key: String) -> String {
        if isHuggingFaceCredential(key) || isEngineEnvironmentCredential(key) || compact(key) == "SPINLOOPAPITOKEN" {
            return "ENV \(normalized(key))"
        }
        return "ENV"
    }

    private static func classifyParameter(_ key: String) -> ParameterCredential? {
        if let canonical = canonicalParameterKey(key) {
            switch canonical {
            case "api-key": return .engineAPIKey
            case "api-key-file": return .engineAPIKeyFile
            case "hf-token": return .huggingFace
            default: break
            }
        }
        return isCredentialName(key) ? .unsupported : nil
    }

    private static func validateLayer(_ layer: [String: String]) throws {
        for (key, value) in layer where !value.isEmpty {
            if key == daemonToken { continue }
            if isHuggingFaceCredential(key) || isEngineEnvironmentCredential(key) || isCredentialName(key) {
                try rejectEnvironmentCredential(key)
            }
        }
    }

    private static func rejectEnvironmentCredential(_ key: String) throws {
        if isHuggingFaceCredential(key) { throw huggingFaceError() }
        throw ResolutionFailure.invalid(
            "an environment credential cannot be represented safely for daemon deployment; use SPINLOOP_API_TOKEN for daemon authentication or a supported engine api-key parameter"
        )
    }

    private static func huggingFaceError() -> ResolutionFailure {
        .invalid("HF_TOKEN, hf-token, and hft are credentials and cannot be represented safely for daemon deployment; remove them or use a supported credential mechanism")
    }

    private static func daemonTokenReferenceError(location: String) -> ResolutionFailure {
        .invalid("SPINLOOP_API_TOKEN is restricted to daemon Authorization and cannot be used in \(location)")
    }

    private static func validateURLCredentials(_ raw: String, assumeScheme: Bool, location: String) throws {
        if !assumeScheme && !raw.contains("://") { return }
        let value = raw.contains("://") ? raw : "http://\(raw)"
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return
        }
        if components.user != nil || components.password != nil {
            throw ResolutionFailure.invalid("\(location) URL credentials are not supported for daemon deployment")
        }
    }

    private static func normalized(_ key: String) -> String {
        let input = key.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        var previous: Character?
        for character in input {
            if !character.isLetter && !character.isNumber {
                result += "_"
                previous = character
                continue
            }
            if character.isUppercase, let previous, previous.isLowercase || previous.isNumber {
                result += "_"
            }
            result += String(character).uppercased()
            previous = character
        }
        return result
    }

    private static func compact(_ key: String) -> String {
        normalized(key).replacingOccurrences(of: "_", with: "")
    }

    private static func isHuggingFaceCredential(_ key: String) -> Bool {
        ["HFTOKEN", "HUGGINGFACEHUBTOKEN", "HFT"].contains(compact(key))
    }

    private static func isEngineEnvironmentCredential(_ key: String) -> Bool {
        ["APIKEY", "APIKEYFILE", "ENGINEAPIKEY", "ENGINEKEY", "ENGINEAPIKEYFILE"].contains(compact(key))
    }

    private static func isCredentialName(_ key: String) -> Bool {
        let name = normalized(key)
        let compactName = compact(key)
        if ["TOKEN", "SECRET", "PASSWORD", "PASSWD", "CREDENTIAL", "CREDENTIALS", "KEY"].contains(name)
            || ["TOKEN", "SECRET", "PASSWORD", "PASSWD", "CREDENTIAL", "CREDENTIALS", "KEY"].contains(compactName) {
            return true
        }
        return name.hasSuffix("_TOKEN")
            || name.hasSuffix("_SECRET")
            || name.hasSuffix("_PASSWORD")
            || name.hasSuffix("_PASSWD")
            || name.hasSuffix("_API_KEY")
            || name.hasSuffix("_APIKEY")
            || name.hasSuffix("_PRIVATE_KEY")
            || name.hasSuffix("_KEY")
            || name.hasSuffix("_ACCESS_KEY_ID")
            || name.hasSuffix("_SECRET_ACCESS_KEY")
            || name.contains("_ACCESS_KEY_")
            || compactName.hasSuffix("APITOKEN")
            || compactName.hasSuffix("APISECRET")
            || compactName.hasSuffix("APIPASSWORD")
    }

    private static func isNameStart(_ character: Character) -> Bool {
        character == "_" || character.isLetter
    }

    private static func isNameCharacter(_ character: Character) -> Bool {
        isNameStart(character) || character.isNumber
    }
}

private struct DeployConfigDerivation {
    let selection: SpinloopSelection
    let source: ResolvedSource
    let presetSource: ResolvedSource?
    let variables: [String: String]
    let session: URLSession

    func resolvedPresetLocation() throws -> URL? {
        guard !selection.preset.isEmpty else { return nil }
        return try presetLocation(selection.preset, source: source)
    }

    func makeRequest() async throws -> StartRequest {
        let runner: String
        switch selection.provider {
        case "llamacpp", "vllm", "mtplx": runner = selection.provider
        default:
            throw ResolutionFailure.invalid("PROVIDER is not supported by the daemon deploy config")
        }

        var global: [PresetParameter] = []
        var section: [PresetParameter] = []
        if !selection.preset.isEmpty {
            let preset: ResolvedSource
            if let presetSource {
                preset = presetSource
            } else if let location = try resolvedPresetLocation() {
                // This fallback is useful for isolated derivation callers. The
                // production resolver always supplies the preloaded snapshot.
                preset = try await SourceLoader(session: session).load(location: location)
            } else {
                throw ResolutionFailure.invalid("preset reference is invalid")
            }
            let document = try PresetDocument.parse(preset.text)
            global = try document.global.map { try expand($0) }
            section = try document.select(selection.alias).map { try expand($0) }
        }
        // Spinloop PARAM values were expanded once with the layered
        // environment above; expanding them again would reinterpret a literal
        // dollar produced by `$$`.
        let parameters = selection.parameters.map { PresetParameter(key: $0.key, value: $0.value) }

        var model = selection.model
        if model.isEmpty {
            model = parameterModel(parameters, runner: runner) ?? ""
        }
        if model.isEmpty {
            let key = runner == "mtplx" ? "model" : "hf"
            model = presetValue(key, layers: [global, section], runner: runner)
        }
        guard !model.isEmpty else {
            throw ResolutionFailure.invalid("nothing to deploy: set MODEL or a model PARAM in the Spinloop source")
        }
        let modelParts = model.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let modelID = modelParts[0]
        let quant = modelParts.count == 2 ? modelParts[1] : ""

        var context = selection.context
        if context.isEmpty {
            let key: String
            switch runner {
            case "llamacpp": key = "ctx-size"
            case "vllm": key = "max-model-len"
            default: key = "context-window"
            }
            context = presetValue(key, layers: [global, section, parameters], runner: runner)
        }
        let contextSize = try context.isEmpty ? nil : Self.parseContext(context)
        var parallel = selection.parallel
        if parallel.isEmpty {
            let key: String
            switch runner {
            case "llamacpp": key = "parallel"
            case "vllm": key = "max-num-seqs"
            default: key = "max-active-requests"
            }
            parallel = presetValue(key, layers: [global, section, parameters], runner: runner)
        }
        let parallelCount = try parallel.isEmpty ? nil : Self.parseParallel(parallel)
        let servedName = selection.alias.isEmpty ? modelID : selection.alias

        var layers = [global, section, parameters].map { layer in
            layer.filter { !Self.nodeOwned($0.key, runner: runner) }
        }
        if !selection.baseURL.isEmpty {
            layers.append(try Self.bindParameters(selection.baseURL))
        }
        let (serveArgs, engineApiKey) = try Self.flagsPreservingCredentials(layers, runner: runner)
        return StartRequest(
            runner: runner,
            modelId: modelID,
            quant: quant.isEmpty ? nil : quant,
            contextSize: contextSize,
            parallel: parallelCount,
            servedModelName: servedName,
            serveArgs: serveArgs,
            companions: nil,
            spinloopVersion: nil,
            instanceType: nil,
            engineApiKey: engineApiKey
        )
    }

    private func expand(_ parameter: PresetParameter) throws -> PresetParameter {
        PresetParameter(
            key: parameter.key,
            value: try CredentialPolicy.expand(
                parameter.value,
                variables: variables,
                location: "preset parameter"
            )
        )
    }

    private func presetLocation(_ value: String, source: ResolvedSource) throws -> URL {
        if let components = URLComponents(string: value), let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            guard let url = components.url else { throw ResolutionFailure.invalid("invalid preset URL") }
            guard components.user == nil, components.password == nil else {
                throw ResolutionFailure.invalid("preset URL credentials are not supported")
            }
            return url
        }
        if (value as NSString).isAbsolutePath {
            return URL(fileURLWithPath: value)
        }
        if source.location.isFileURL {
            return source.location.deletingLastPathComponent().appendingPathComponent(value)
        }
        guard let url = URL(string: value, relativeTo: source.location)?.absoluteURL else {
            throw ResolutionFailure.invalid("invalid preset reference")
        }
        return url
    }

    private func parameterModel(_ parameters: [PresetParameter], runner: String) -> String? {
        let flags: [String]
        switch runner {
        case "llamacpp": flags = ["hf-repo", "model", "hf-file"]
        case "mtplx": flags = ["model"]
        default: flags = []
        }
        var result: String?
        for parameter in parameters {
            let key = Self.canonical(parameter.key, runner: runner)
            if flags.contains(key), !parameter.value.trimmingCharacters(in: .whitespaces).isEmpty {
                result = parameter.value
            }
        }
        return result
    }

    private func presetValue(_ key: String, layers: [[PresetParameter]], runner: String) -> String {
        let wanted = Self.canonical(key, runner: runner)
        var value = ""
        for layer in layers {
            for parameter in layer where Self.canonical(parameter.key, runner: runner) == wanted {
                value = parameter.value
            }
        }
        return value
    }

    private static func nodeOwned(_ key: String, runner: String) -> Bool {
        let name = canonical(key, runner: runner)
        if ["host", "port", "spec-draft-model", "mmproj"].contains(name) { return false }
        // vLLM takes its model positionally, but its deployment preset still
        // uses `hf` as the model key. Do not also pass that key as a raw flag.
        if runner == "vllm" && name == "hf" { return true }
        var owned: Set<String> = [
            "model", "model-url", "hf-repo", "hf-file", "alias", "metrics", "model-id",
            "max-concurrent-requests"
        ]
        // Context and parallelism are computed by the daemon in each runner's
        // own vocabulary. Do not drop another runner's raw key, and do not leave
        // a raw computed flag alongside the deploy config's value.
        switch runner {
        case "llamacpp":
            owned.formUnion(["ctx-size", "parallel"])
        case "vllm":
            owned.formUnion(["max-model-len", "max-num-seqs"])
        default:
            owned.formUnion(["context-window", "max-active-requests"])
        }
        return owned.contains(name)
    }

    /// Applies credential semantics before rendering serve arguments. A literal
    /// engine API key is carried in StartRequest.engineApiKey so the daemon can
    /// use its private key-file mechanism. A key-file *path* is not a secret and
    /// remains in serveArgs for runners that support it. Hugging Face tokens and
    /// unsupported credential forms fail closed without including their values
    /// in an error or sending a request.
    private static func flagsPreservingCredentials(_ layers: [[PresetParameter]], runner: String) throws -> (serveArgs: [String], engineApiKey: String?) {
        // Validate every layer before merging, so a higher layer cannot hide a
        // credential that was present in the preset or an earlier PARAM line.
        for layer in layers {
            for parameter in layer {
                try CredentialPolicy.validateParameterForRunner(parameter, runner: runner)
            }
        }
        let merged = mergedParameters(layers, runner: runner)
        var retained: [PresetParameter] = []
        var engineApiKey: String?
        var apiKeyFile: String?
        for parameter in merged {
            let credential = try CredentialPolicy.validateParameterForRunner(parameter, runner: runner)
            let value = parameter.value.trimmingCharacters(in: .whitespaces)
            switch credential {
            case .engineAPIKey:
                engineApiKey = value
            case .engineAPIKeyFile:
                apiKeyFile = value
                retained.append(parameter)
            case .huggingFace, .unsupported:
                // validateParameterForRunner has already rejected these; keep
                // a safe fail-closed branch if this function is changed.
                throw ResolutionFailure.invalid("unsupported credential cannot be rendered as a serve argument")
            case nil:
                retained.append(parameter)
            }
        }
        try CredentialPolicy.validateCredentialConflict(
            hasAPIKey: engineApiKey != nil,
            hasAPIKeyFile: apiKeyFile != nil
        )
        return (renderFlags(retained, runner: runner), engineApiKey)
    }

    private static func mergedParameters(_ layers: [[PresetParameter]], runner: String) -> [PresetParameter] {
        var merged: [PresetParameter] = []
        var indices: [String: Int] = [:]
        for layer in layers {
            for parameter in layer {
                let key = canonical(parameter.key, runner: runner)
                if let index = indices[key] {
                    merged[index] = parameter
                } else {
                    indices[key] = merged.count
                    merged.append(parameter)
                }
            }
        }
        return merged
    }

    private static func renderFlags(_ merged: [PresetParameter], runner: String) -> [String] {
        // Only llama.cpp's dialect treats these as bare booleans. vLLM and
        // MTPLX use long-form flags with values, including verbose=false.
        let boolean: Set<String> = runner == "llamacpp" ? [
            "mmap", "no-mmap", "jinja", "kv-unified", "spec-default", "cont-batching", "no-cont-batching",
            "mlock", "embedding", "embeddings", "verbose", "cpu-moe", "color", "mmproj-auto", "no-mmproj"
        ] : []
        var result: [String] = []
        for parameter in merged {
            let name = canonical(parameter.key, runner: runner)
            let flag = name.count == 1 ? "-\(name)" : "--\(name)"
            let value = parameter.value.trimmingCharacters(in: .whitespaces)
            if boolean.contains(name) {
                if !["0", "false", "off", "no"].contains(value.lowercased()) { result.append(flag) }
            } else {
                result.append(flag)
                if !value.isEmpty { result.append(value) }
            }
        }
        return result
    }

    private static func canonical(_ key: String, runner: String) -> String {
        if let credential = CredentialPolicy.canonicalParameterKey(key) {
            return credential
        }
        let name = key.trimmingCharacters(in: .whitespaces).lowercased()
        guard runner == "llamacpp" else { return name }
        let aliases = [
            "hf": "hf-repo", "hfr": "hf-repo", "hff": "hf-file", "hft": "hf-token",
            "ngl": "n-gpu-layers", "fa": "flash-attn", "ctk": "cache-type-k", "ctv": "cache-type-v",
            "ub": "ubatch-size", "np": "parallel", "ns": "sequences", "cb": "cont-batching",
            "dt": "defrag-thold", "dev": "device", "ot": "override-tensor", "sm": "split-mode",
            "ts": "tensor-split", "mg": "main-gpu", "mm": "mmproj", "mmu": "mmproj-url",
            "mu": "model-url", "tb": "threads-batch", "to": "timeout", "kvu": "kv-unified",
            "md": "spec-draft-model", "model-draft": "spec-draft-model", "hfd": "spec-draft-hf",
            "hfrd": "spec-draft-hf", "hf-repo-draft": "spec-draft-hf", "ngld": "spec-draft-ngl",
            "gpu-layers-draft": "spec-draft-ngl", "n-gpu-layers-draft": "spec-draft-ngl",
            "t": "threads", "c": "ctx-size", "n": "n-predict", "b": "batch-size", "s": "seed",
            "m": "model", "a": "alias", "v": "verbose", "p": "prompt"
        ]
        return aliases[name] ?? name
    }

    private static func parseContext(_ value: String) throws -> Int {
        var text = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "_", with: "").replacingOccurrences(of: " ", with: "")
        for suffix in ["tokens", "token", "toks", "tok"] where text.hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count))
            break
        }
        var multiplier = 1.0
        if let last = text.last {
            switch last {
            case "k": multiplier = 1_000; text = String(text.dropLast())
            case "m": multiplier = 1_000_000; text = String(text.dropLast())
            case "g", "b": multiplier = 1_000_000_000; text = String(text.dropLast())
            case "t": multiplier = 1_000_000_000_000; text = String(text.dropLast())
            default: break
            }
        }
        guard let number = Double(text), number * multiplier >= 1 else {
            throw ResolutionFailure.invalid("invalid CONTEXT size; expected a positive size such as 32k")
        }
        return Int(number * multiplier)
    }

    private static func parseParallel(_ value: String) throws -> Int {
        guard let count = Int(value.trimmingCharacters(in: .whitespaces)), count > 0 else {
            throw ResolutionFailure.invalid("invalid PARALLEL; expected a positive integer")
        }
        return count
    }

    private static func bindParameters(_ raw: String) throws -> [PresetParameter] {
        let value = raw.contains("://") ? raw : "http://\(raw)"
        guard let components = URLComponents(string: value), let host = components.host else {
            throw ResolutionFailure.invalid("invalid BASEURL; expected a URL with a host")
        }
        guard components.user == nil, components.password == nil else {
            throw ResolutionFailure.invalid("BASEURL credentials are not supported for daemon deployment")
        }
        var result = [PresetParameter(key: "host", value: host)]
        if let port = components.port { result.append(PresetParameter(key: "port", value: String(port))) }
        return result
    }
}
