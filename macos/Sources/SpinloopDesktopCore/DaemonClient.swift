import Foundation

public enum DaemonClientError: Error, Equatable, LocalizedError {
    case invalidURL(String)
    case remoteHTTPURL
    case invalidAlias(String)
    case aliasOperationUnsupported
    case logsOperationUnsupported
    case invalidInstanceID
    case httpStatus(Int, String)
    case invalidResponse(String)
    case missingInstanceID
    case transportFailure
    case tokenResolutionFailed
    case ambiguousToken
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            // Associated values are retained for source compatibility, but are
            // never rendered: a URL can contain userinfo or another secret.
            return "Invalid daemon address."
        case .remoteHTTPURL:
            return "Remote daemon addresses must use HTTPS. Use an HTTPS URL for a remote daemon or loopback HTTP for a local daemon."
        case .invalidAlias:
            // Alias values can themselves be credential-bearing URLs or paths.
            return "Invalid alias. Use a registered plain alias name, not a path or URL."
        case .aliasOperationUnsupported:
            return "This daemon client does not support alias operations."
        case .logsOperationUnsupported:
            return "This daemon client does not support log operations."
        case .invalidInstanceID:
            return "An instance ID is required for this daemon request."
        case .httpStatus(let status, _):
            // Daemon error payloads are not trusted UI text. They can echo any
            // credential supplied by the caller or another configuration layer.
            return "Daemon request failed (HTTP \(status)); response details were withheld."
        case .invalidResponse:
            return "Invalid daemon response; response details were withheld."
        case .missingInstanceID:
            return "Start response did not include an instance ID."
        case .transportFailure:
            return "Daemon request failed; check the daemon connection."
        case .tokenResolutionFailed:
            return "Cannot resolve the daemon token from the selected Spinloop configuration."
        case .ambiguousToken:
            return "Daemon token is ambiguous across aliases; select one alias and retry."
        case .cancelled:
            return "Daemon request cancelled."
        }
    }
}

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

private final class DaemonURLSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // Return the redirect response to the caller instead of following it.
        // In particular, never forward daemon credentials or a start body to a
        // different origin, including a remote plain-HTTP origin.
        completionHandler(nil)
    }
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession
    private let redirectDelegate: DaemonURLSessionDelegate

    public init(session: URLSession = .shared) {
        // A URLSession's delegate is fixed when it is created. Recreate the
        // session with the injected configuration so custom URLProtocol and
        // other configuration survives, while installing the no-redirect
        // delegate required by every daemon transport.
        let delegate = DaemonURLSessionDelegate()
        self.redirectDelegate = delegate
        self.session = URLSession(
            configuration: session.configuration,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

public protocol DaemonClient: Sendable {
    func ping() async throws -> PingResponse
    func listAliases() async throws -> [Alias]
    func listInstances() async throws -> [EngineInstance]
    func status(instanceId: String) async throws -> EngineInstance
    func metrics(instanceId: String) async throws -> EngineMetrics
    func logs(instanceId: String) async throws -> LogsResponse
    func logs(instanceId: String, offset: Int64) async throws -> LogsResponse
    func start(_ request: StartRequest) async throws -> StartResponse
    func aliasMetadata(alias: String) async throws -> AliasMetadataResponse
    func startAlias(alias: String) async throws -> AliasStartResponse
    func stop(_ request: StopRequest) async throws
}

/// Existing instance-only clients remain source-compatible. They fail closed
/// with a sanitised error unless they explicitly implement the alias operations.
public extension DaemonClient {
    func ping() async throws -> PingResponse {
        throw DaemonClientError.transportFailure
    }

    func listAliases() async throws -> [Alias] {
        throw DaemonClientError.aliasOperationUnsupported
    }

    func aliasMetadata(alias: String) async throws -> AliasMetadataResponse {
        throw DaemonClientError.aliasOperationUnsupported
    }

    func startAlias(alias: String) async throws -> AliasStartResponse {
        throw DaemonClientError.aliasOperationUnsupported
    }

    func logs(instanceId: String) async throws -> LogsResponse {
        throw DaemonClientError.logsOperationUnsupported
    }

    func logs(instanceId: String, offset: Int64) async throws -> LogsResponse {
        throw DaemonClientError.logsOperationUnsupported
    }
}

/// Resolves a bearer token at request time through the configured provider.
/// Process or explicitly injected credentials remain in memory and are never
/// persisted or included in request bodies, URLs, or logs.
public protocol DaemonTokenProviding: Sendable {
    func token() async throws -> String?
}

public struct StaticDaemonTokenProvider: DaemonTokenProviding {
    private let value: String?

    public init(_ value: String?) {
        self.value = value?.isEmpty == true ? nil : value
    }

    public func token() async throws -> String? {
        value
    }
}

/// A small client for the vendored multi-engine contract. It deliberately has
/// no singular /v1/status, /v1/metrics, or stored-config fallback.
public final class URLSessionDaemonClient: DaemonClient, @unchecked Sendable {
    public let baseURL: URL
    private let token: String?
    private let tokenProvider: (any DaemonTokenProviding)?
    private let transport: any HTTPTransport
    private let decoder: JSONDecoder

    public init(
        baseURL: URL,
        token: String? = nil,
        tokenProvider: (any DaemonTokenProviding)? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.baseURL = baseURL
        self.token = token?.isEmpty == true ? nil : token
        self.tokenProvider = tokenProvider
        self.transport = transport
        self.decoder = JSONDecoder()
    }

    public func ping() async throws -> PingResponse {
        let response: PingResponse = try await send(.get, path: "/v1/ping")
        guard response.status == "ok",
              !response.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DaemonClientError.invalidResponse("")
        }
        return response
    }

    public func listAliases() async throws -> [Alias] {
        let response: AliasListResponse = try await send(.get, path: "/v1/aliases")
        return try response.aliases.map { entry in
            let name = try Self.validAlias(entry.alias)
            return Alias(name: name, status: entry.status)
        }
    }

    public func listInstances() async throws -> [EngineInstance] {
        let response: EngineListResponse = try await send(.get, path: "/v1/engines")
        return response.instances
    }

    public func status(instanceId: String) async throws -> EngineInstance {
        let id = try Self.validInstanceID(instanceId)
        return try await send(.get, path: "/v1/engines/\(Self.escape(id))")
    }

    public func metrics(instanceId: String) async throws -> EngineMetrics {
        let id = try Self.validInstanceID(instanceId)
        return try await send(.get, path: "/v1/engines/\(Self.escape(id))/metrics")
    }

    public func logs(instanceId: String) async throws -> LogsResponse {
        let id = try Self.validInstanceID(instanceId)
        return try await send(.get, path: "/v1/engines/\(Self.escape(id))/logs")
    }

    public func logs(instanceId: String, offset: Int64) async throws -> LogsResponse {
        let id = try Self.validInstanceID(instanceId)
        guard offset >= 0 else { throw DaemonClientError.invalidResponse("") }
        return try await send(
            .get,
            path: "/v1/engines/\(Self.escape(id))/logs",
            queryItems: [URLQueryItem(name: "offset", value: String(offset))]
        )
    }

    public func start(_ request: StartRequest) async throws -> StartResponse {
        guard !request.runner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DaemonClientError.invalidResponse("start requires a deploy config with a runner")
        }
        let body = try JSONEncoder().encode(request)
        let response: StartResponse = try await send(.post, path: "/v1/start", body: body)
        guard let id = response.instanceId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            throw DaemonClientError.missingInstanceID
        }
        return response
    }

    public func aliasMetadata(alias: String) async throws -> AliasMetadataResponse {
        let request = try await makeAliasRequest(.get, alias: alias, isStart: false)
        let response: AliasMetadataResponse = try await send(request)
        return response
    }

    public func startAlias(alias: String) async throws -> AliasStartResponse {
        let request = try await makeAliasRequest(.post, alias: alias, isStart: true)
        let response: AliasStartResponse = try await send(request)
        guard let id = response.instanceId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            throw DaemonClientError.missingInstanceID
        }
        return response
    }

    public func stop(_ request: StopRequest) async throws {
        // StopRequest's initializer is the policy boundary. Revalidate here as
        // well so a decoded or manually constructed value cannot send an
        // ambiguous request.
        let checked: StopRequest
        if request.all == true {
            guard request.instanceId == nil else {
                throw StopPolicyError.ambiguousTarget
            }
            guard request.allConfirmed else {
                throw StopPolicyError.confirmationRequired
            }
            checked = try StopRequest(all: true, confirmed: true)
        } else {
            checked = try StopPolicy.request(instanceId: request.instanceId)
        }
        let data = try JSONEncoder().encode(checked)
        let request = try await makeRequest(.post, path: "/v1/stop", body: data)
        _ = try await perform(request)
    }

    private enum Method {
        case get
        case post
    }

    private func send<T: Decodable>(
        _ method: Method,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        let request = try await makeRequest(method, path: path, queryItems: queryItems, body: body)
        return try await send(request)
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data = try await perform(request)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            // Decoder descriptions can contain response key paths. Do not send
            // them to the UI, where a daemon may have echoed a secret.
            throw DaemonClientError.invalidResponse("")
        }
    }

    private func makeAliasRequest(_ method: Method, alias: String, isStart: Bool) async throws -> URLRequest {
        let name = try Self.validAlias(alias)
        let escaped = try Self.escapeAlias(name)
        let path = "/v1/aliases/\(escaped)" + (isStart ? "/start" : "")
        // Alias start derives everything on the daemon. Never accept or encode
        // a StartRequest, source, environment, or engine credential here.
        let body = isStart ? Data("{}".utf8) : nil
        return try await makeRequest(method, path: path, body: body)
    }

    private func makeRequest(
        _ method: Method,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> URLRequest {
        // Every operation, not just alias start, must pass this check before
        // resolving a token or invoking the transport. Remote plain HTTP must
        // never disclose a bearer token or an explicit engine credential.
        try Self.preflightDaemonURL(baseURL)
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw DaemonClientError.invalidURL("")
        }
        guard components.user == nil, components.password == nil else {
            throw DaemonClientError.invalidURL("")
        }
        let basePath = components.percentEncodedPath
        components.percentEncodedPath = (basePath.hasSuffix("/") ? String(basePath.dropLast()) : basePath) + path
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw DaemonClientError.invalidURL("")
        }
        let resolvedToken: String?
        if let tokenProvider {
            do {
                resolvedToken = try await tokenProvider.token()
            } catch let error as DaemonClientError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Token-provider errors can include file or URL diagnostics;
                // keep those details out of localized UI errors as well.
                throw DaemonClientError.tokenResolutionFailed
            }
        } else {
            resolvedToken = token
        }
        var request = URLRequest(url: url)
        request.httpMethod = method == .get ? "GET" : "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let resolvedToken, !resolvedToken.isEmpty {
            request.setValue("Bearer \(resolvedToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    @discardableResult
    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Transport errors are not guaranteed to be secret-free either.
            throw DaemonClientError.transportFailure
        }
        guard let http = response as? HTTPURLResponse else {
            throw DaemonClientError.invalidResponse("")
        }
        guard (200..<300).contains(http.statusCode) else {
            // Deliberately do not decode or copy the response body. The status
            // is sufficient for localization and cannot echo a layered secret.
            throw DaemonClientError.httpStatus(http.statusCode, "")
        }
        return data
    }

    private static func validInstanceID(_ id: String) throws -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DaemonClientError.invalidInstanceID }
        return trimmed
    }

    private static func validAlias(_ alias: String) throws -> String {
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed == alias,
              !alias.contains("/"),
              !alias.contains("\\"),
              alias != ".",
              alias != "..",
              !alias.hasPrefix("-"),
              alias.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !alias.contains("://"),
              !hasHTTPURLScheme(alias) else {
            throw DaemonClientError.invalidAlias("")
        }
        return alias
    }

    private static func hasHTTPURLScheme(_ alias: String) -> Bool {
        guard let colon = alias.firstIndex(of: ":") else { return false }
        let scheme = alias[..<colon].lowercased()
        return scheme == "http" || scheme == "https"
    }

    static func preflightDaemonURL(_ url: URL) throws {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty,
              components.query == nil,
              components.fragment == nil else {
            throw DaemonClientError.invalidURL("")
        }
        if scheme == "http" && !isLoopbackHost(host) {
            throw DaemonClientError.remoteHTTPURL
        }
    }

    private static func isLoopbackHost(_ host: String) -> Bool {
        var normalized = host
        if normalized.hasPrefix("[") && normalized.hasSuffix("]") {
            normalized = String(normalized.dropFirst().dropLast())
        }
        if normalized.caseInsensitiveCompare("localhost") == .orderedSame {
            return true
        }
        let lowercase = normalized.lowercased()
        if lowercase == "::1" || lowercase == "0:0:0:0:0:0:0:1" {
            return true
        }
        if lowercase.hasPrefix("::ffff:") {
            return isLoopbackIPv4(String(lowercase.dropFirst(7)))
        }
        return isLoopbackIPv4(normalized)
    }

    private static func isLoopbackIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "127" else { return false }
        return parts.allSatisfy { part in
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isNumber }),
                  let value = Int(part) else {
                return false
            }
            return (0...255).contains(value)
        }
    }

    private static func escapeAlias(_ value: String) throws -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let escaped = value.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw DaemonClientError.invalidAlias("")
        }
        return escaped
    }

    private static func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// Coordinates one refresh at a time. A newer refresh cancels the old task;
/// callers use the generation to prevent a late response replacing newer data.
public final class DaemonRefresher: @unchecked Sendable {
    private var task: Task<Void, Never>?
    private var generation = 0
    private let lock = NSLock()

    public init() {}

    public func refresh(
        client: any DaemonClient,
        onSnapshot: @escaping @Sendable (Result<DaemonSnapshot, Error>) -> Void
    ) {
        lock.lock()
        generation += 1
        let current = generation
        task?.cancel()
        let newTask = Task {
            do {
                let snapshot = try await Self.fetch(client: client)
                if self.isCurrent(current), !Task.isCancelled {
                    onSnapshot(.success(snapshot))
                }
            } catch is CancellationError {
                // A superseded refresh is not an error to display.
            } catch {
                if self.isCurrent(current), !Task.isCancelled {
                    onSnapshot(.failure(error))
                }
            }
        }
        task = newTask
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        generation += 1
        task?.cancel()
        task = nil
        lock.unlock()
    }

    private func isCurrent(_ value: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == value
    }

    private static func fetch(client: any DaemonClient) async throws -> DaemonSnapshot {
        let instances = try await client.listInstances()
        var metrics: [String: EngineMetrics] = [:]
        var firstError: Error?
        for instance in instances {
            guard let id = instance.instanceId, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            do {
                metrics[id] = try await client.metrics(instanceId: id)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError {
            throw firstError
        }
        return DaemonSnapshot(instances: instances, metrics: metrics)
    }
}

public struct DaemonSnapshot: Equatable, Sendable {
    public var instances: [EngineInstance]
    public var metrics: [String: EngineMetrics]

    public init(instances: [EngineInstance], metrics: [String: EngineMetrics]) {
        self.instances = instances
        self.metrics = metrics
    }
}
