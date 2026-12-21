import Foundation
import XCTest
@testable import SpinloopDesktopCore

final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    var handler: (URLRequest) throws -> (Data, URLResponse)

    init(handler: @escaping (URLRequest) throws -> (Data, URLResponse)) {
        self.handler = handler
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.lock()
        recorded.append(request)
        lock.unlock()
        return try handler(request)
    }
}

final class DaemonClientTests: XCTestCase {
    private func response(_ request: URLRequest, status: Int = 200, body: String) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    func testInstanceRoutesAndOptionalMetrics() async throws {
        let transport = FakeTransport { request in
            switch request.url?.path {
            case "/v1/engines":
                return self.response(request, body: #"{"instances":[{"instanceId":"one","state":"running","model":"org/model"}]}"#)
            case "/v1/engines/one":
                return self.response(request, body: #"{"instanceId":"one","state":"running","runner":"llamacpp"}"#)
            case "/v1/engines/one/metrics":
                return self.response(request, body: #"{"state":"running","speed":9.5}"#)
            default:
                return self.response(request, status: 404, body: #"{"error":"not found"}"#)
            }
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let instances = try await client.listInstances()
        XCTAssertEqual(instances.first?.instanceId ?? "", "one")
        let status = try await client.status(instanceId: "one")
        XCTAssertEqual(status.runner, "llamacpp")
        let metrics = try await client.metrics(instanceId: "one")
        XCTAssertEqual(metrics.speed, 9.5)
        XCTAssertNil(metrics.cpu)
        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/v1/engines", "/v1/engines/one", "/v1/engines/one/metrics"])
    }

    func testStopSendsExplicitBodyAndRejectsInvalidDecodedRequest() async throws {
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        try await client.stop(StopPolicy.request(instanceId: "one"))
        try await client.stop(StopPolicy.request(all: true, confirmed: true))
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(String(data: transport.requests[0].httpBody!, encoding: .utf8), #"{"instanceId":"one"}"#)
        XCTAssertEqual(String(data: transport.requests[1].httpBody!, encoding: .utf8), #"{"all":true}"#)

        let invalid = try JSONDecoder().decode(StopRequest.self, from: Data(#"{"instanceId":" "}"#.utf8))
        do {
            try await client.stop(invalid)
            XCTFail("invalid stop was sent")
        } catch {
            XCTAssertTrue(error is StopPolicyError)
        }
        let ambiguous = try JSONDecoder().decode(StopRequest.self, from: Data(#"{"instanceId":"one","all":true}"#.utf8))
        do {
            try await client.stop(ambiguous)
            XCTFail("ambiguous stop was sent")
        } catch {
            XCTAssertEqual(error as? StopPolicyError, .ambiguousTarget)
        }
        let unconfirmed = try JSONDecoder().decode(StopRequest.self, from: Data(#"{"all":true}"#.utf8))
        do {
            try await client.stop(unconfirmed)
            XCTFail("unconfirmed stop-all was sent")
        } catch {
            XCTAssertEqual(error as? StopPolicyError, .confirmationRequired)
        }
        XCTAssertEqual(transport.requests.count, 2, "invalid stop must not perform network I/O")
    }

    func testStartRequiresConfigAndDecodesFlattenedInstanceStatus() async throws {
        let transport = FakeTransport { request in
            XCTAssertEqual(request.url?.path, "/v1/start")
            let body = String(data: request.httpBody!, encoding: .utf8)
            XCTAssertTrue(body?.contains("\"runner\":\"llamacpp\"") == true)
            return self.response(request, body: #"{"instanceId":"new-id","state":"running","model":"org/model"}"#)
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let started = try await client.start(StartRequest(runner: "llamacpp", modelId: "org/model"))
        XCTAssertEqual(started.instanceId ?? "", "new-id")
        XCTAssertEqual(started.state, .running)
    }

    func testStartRejectsResponseWithoutInstanceID() async throws {
        let transport = FakeTransport { request in self.response(request, body: #"{"state":"running"}"#) }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        do {
            _ = try await client.start(StartRequest(runner: "llamacpp", modelId: "org/model"))
            XCTFail("start without an instance ID was reported as success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("instance ID"))
        }
    }

    func testConnectionFailureIsSurfacedWithoutTransportDetails() async throws {
        let transport = FakeTransport { _ in
            throw URLError(.notConnectedToInternet, userInfo: [NSLocalizedDescriptionKey: "secret-transport-detail"])
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        do {
            _ = try await client.listInstances()
            XCTFail("connection failure was ignored")
        } catch {
            XCTAssertEqual(error as? DaemonClientError, .transportFailure)
            XCTAssertFalse(error.localizedDescription.contains("secret-transport-detail"))
        }
        XCTAssertEqual(transport.requests.count, 1)
    }

    func testAuthenticationFailureWithholdsResponseBodyAndSecret() async throws {
        let secret = "arbitrary-layered-secret"
        let transport = FakeTransport { request in
            self.response(request, status: 401, body: "{\"error\":\"bad token \(secret)\"}")
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, token: secret, transport: transport)
        do {
            _ = try await client.listInstances()
            XCTFail("authentication error was ignored")
        } catch {
            XCTAssertEqual(error as? DaemonClientError, .httpStatus(401, ""))
            XCTAssertTrue(error.localizedDescription.contains("HTTP 401"))
            XCTAssertFalse(error.localizedDescription.contains(secret))
            XCTAssertFalse(error.localizedDescription.contains("bad token"))
        }
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer \(secret)")
    }
}
