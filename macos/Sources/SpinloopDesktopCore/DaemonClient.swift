import Foundation

public enum DaemonClientError: Error, Equatable, LocalizedError {
    case invalidURL(String)
    case invalidInstanceID
    case httpStatus(Int, String)
    case invalidResponse(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let value):
            return "Invalid daemon address: \(value)"
        case .invalidInstanceID:
            return "An instance ID is required for this daemon request."
        case .httpStatus(let status, let message):
            return "Daemon request failed (HTTP \(status))\(message.isEmpty ? "" : ": \(message)")"
        case .invalidResponse(let message):
            return "Invalid daemon response: \(message)"
        case .cancelled:
            return "Daemon request cancelled."
        }
    }
}

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

public protocol DaemonClient: Sendable {
    func listInstances() async throws -> [EngineInstance]
    func status(instanceId: String) async throws -> EngineInstance
    func metrics(instanceId: String) async throws -> EngineMetrics
    func start(_ request: StartRequest) async throws -> StartResponse
    func stop(_ request: StopRequest) async throws
}

/// A small client for the vendored multi-engine contract. It deliberately has
/// no singular /v1/status, /v1/metrics, or stored-config fallback.
public final class URLSessionDaemonClient: DaemonClient, @unchecked Sendable {
    public let baseURL: URL
    private let token: String?
    private let transport: any HTTPTransport
    private let decoder: JSONDecoder

    public init(
        baseURL: URL,
        token: String? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.baseURL = baseURL
        self.token = token?.isEmpty == true ? nil : token
        self.transport = transport
        self.decoder = JSONDecoder()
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

    public func start(_ request: StartRequest) async throws -> StartResponse {
        guard !request.runner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DaemonClientError.invalidResponse("start requires a deploy config with a runner")
        }
        let body = try JSONEncoder().encode(request)
        let response: StartResponse = try await send(.post, path: "/v1/start", body: body)
        guard let id = response.instanceId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            throw DaemonClientError.invalidResponse("start response did not include an instanceId")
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
        let request = try makeRequest(.post, path: "/v1/stop", body: data)
        _ = try await perform(request)
    }

    private enum Method {
        case get
        case post
    }

    private func send<T: Decodable>(_ method: Method, path: String, body: Data? = nil) async throws -> T {
        let request = try makeRequest(method, path: path, body: body)
        let data = try await perform(request)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw DaemonClientError.invalidResponse(redacted(error.localizedDescription))
        }
    }

    private func makeRequest(_ method: Method, path: String, body: Data? = nil) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw DaemonClientError.invalidURL(baseURL.absoluteString)
        }
        let basePath = components.percentEncodedPath
        components.percentEncodedPath = (basePath.hasSuffix("/") ? String(basePath.dropLast()) : basePath) + path
        guard let url = components.url else {
            throw DaemonClientError.invalidURL(baseURL.absoluteString)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method == .get ? "GET" : "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    @discardableResult
    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DaemonClientError.invalidResponse("non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? decoder.decode(DaemonErrorPayload.self, from: data).error)
                ?? String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw DaemonClientError.httpStatus(http.statusCode, redacted(message))
        }
        return data
    }

    private func redacted(_ message: String) -> String {
        guard let token, !token.isEmpty else { return message }
        return message.replacingOccurrences(of: token, with: "[redacted]")
    }

    private static func validInstanceID(_ id: String) throws -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DaemonClientError.invalidInstanceID }
        return trimmed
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
