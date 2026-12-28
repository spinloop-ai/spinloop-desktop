import Foundation
import Testing
@testable import SpinloopDesktopCore

private struct FailingTokenProvider: DaemonTokenProviding {
    func token() async throws -> String? {
        throw DaemonClientError.tokenResolutionFailed
    }
}

private struct LegacyDaemonClient: DaemonClient {
    func listInstances() async throws -> [EngineInstance] { [] }
    func status(instanceId: String) async throws -> EngineInstance {
        throw DaemonClientError.invalidInstanceID
    }
    func metrics(instanceId: String) async throws -> EngineMetrics { EngineMetrics() }
    func start(_ request: StartRequest) async throws -> StartResponse {
        throw DaemonClientError.logsOperationUnsupported
    }
    func stop(_ request: StopRequest) async throws {}
}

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

    private func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(request)
        lock.unlock()
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        record(request)
        return try handler(request)
    }
}

private final class RedirectURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var recordedRequests: [URLRequest] = []

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    static func reset() {
        lock.lock()
        recordedRequests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        Self.recordedRequests.append(request)
        Self.lock.unlock()

        if request.url?.host == "127.0.0.1" {
            let status = request.url?.path == "/v1/start" ? 308 : 307
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: nil,
                headerFields: ["Location": "http://example.com/redirected"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("redirect-body-secret".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        // If a redirect is followed, this response makes the unwanted request
        // observable rather than leaving the test waiting on a network server.
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite
struct DaemonClientTests {
    private func response(_ request: URLRequest, status: Int = 200, body: String) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    @Test func testInstanceRoutesAndOptionalMetrics() async throws {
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
        #expect((instances.first?.instanceId ?? "") == "one")
        let status = try await client.status(instanceId: "one")
        #expect(status.runner == "llamacpp")
        let metrics = try await client.metrics(instanceId: "one")
        #expect(metrics.speed == 9.5)
        #expect(metrics.cpu == nil)
        #expect(transport.requests.map { $0.url?.path } == ["/v1/engines", "/v1/engines/one", "/v1/engines/one/metrics"])
    }

    @Test func testLogsUsesEscapedInstanceRouteAndDecodesAllowListedFields() async throws {
        let transport = FakeTransport { request in
            self.response(request, body: #"{"content":"crash-output","nextOffset":42,"size":100,"missing":false,"staleOffset":true,"path":"/private/host-log"}"#)
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            token: "daemon-secret",
            transport: transport
        )

        let logs = try await client.logs(instanceId: "engine/one")

        #expect(logs.content == "crash-output")
        #expect(logs.nextOffset == 42)
        #expect(logs.size == 100)
        #expect(logs.missing == false)
        #expect(logs.staleOffset == true)
        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "http://127.0.0.1:4242/v1/engines/engine%2Fone/logs")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer daemon-secret")
        let encoded = String(data: try JSONEncoder().encode(logs), encoding: .utf8) ?? ""
        #expect(!encoded.contains("/private/host-log"))
    }

    @Test func testLogsWithOffsetUsesQueryAndRejectsNegativeOffset() async throws {
        let transport = FakeTransport { request in
            self.response(request, body: #"{"content":"appended","nextOffset":49,"size":49}"#)
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            token: "daemon-secret",
            transport: transport
        )

        let logs = try await client.logs(instanceId: "engine/one", offset: 42)

        #expect(logs.content == "appended")
        #expect(logs.nextOffset == 49)
        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "http://127.0.0.1:4242/v1/engines/engine%2Fone/logs?offset=42")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer daemon-secret")

        _ = await #expect(throws: DaemonClientError.invalidResponse(""), performing: {
            _ = try await client.logs(instanceId: "engine/one", offset: -1)
        })
        #expect(transport.requests.count == 1)
    }

    @Test func testLegacyClientOffsetLogsFailClosed() async {
        let client = LegacyDaemonClient()

        _ = await #expect(throws: DaemonClientError.logsOperationUnsupported, performing: {
            _ = try await client.logs(instanceId: "one", offset: 0)
        })
    }

    @Test func testLogsDecodesMissingAndRejectsBlankIdentity() async throws {
        let transport = FakeTransport { request in
            self.response(request, body: #"{"content":"","nextOffset":0,"size":0,"missing":true}"#)
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)

        let logs = try await client.logs(instanceId: "one")
        #expect(logs.missing == true)
        _ = await #expect(throws: DaemonClientError.invalidInstanceID, performing: {
            _ = try await client.logs(instanceId: " ")
        })
        #expect(transport.requests.count == 1)
    }

    @Test func testLogsRejectsRemoteHTTPAndWithholdsFailureDetails() async throws {
        let remoteTransport = FakeTransport { request in self.response(request, body: "{}") }
        let remoteClient = URLSessionDaemonClient(
            baseURL: URL(string: "http://daemon.example.com:4242")!,
            token: "remote-secret",
            transport: remoteTransport
        )
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await remoteClient.logs(instanceId: "one")
        })
        #expect(remoteTransport.requests.isEmpty)

        let secret = "log-response-secret"
        let transport = FakeTransport { request in
            self.response(request, status: 500, body: "{\"error\":\"\(secret)\"}")
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let error = await #expect(throws: DaemonClientError.httpStatus(500, ""), performing: {
            _ = try await client.logs(instanceId: "one")
        })
        #expect(error?.localizedDescription.contains(secret) != true)
    }

    @Test func testPingUsesExactRouteAndDecodesVersion() async throws {
        let transport = FakeTransport { request in
            self.response(request, body: #"{"status":"ok","version":"1.2.3"}"#)
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            token: "daemon-secret",
            transport: transport
        )

        let response = try await client.ping()

        #expect(response.status == "ok")
        #expect(response.version == "1.2.3")
        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/v1/ping")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer daemon-secret")
        #expect(request.httpBody == nil)
    }

    @Test func testPingRejectsUnusableResponses() async throws {
        for body in [
            #"{"status":"error","version":"1.2.3"}"#,
            #"{"status":"ok"}"#,
            #"{"status":"ok","version":" "}"#
        ] {
            let transport = FakeTransport { request in self.response(request, body: body) }
            let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
            _ = await #expect(throws: DaemonClientError.invalidResponse(""), performing: {
                _ = try await client.ping()
            })
            #expect(transport.requests.count == 1)
        }
    }

    @Test func testPingWithholdsFailureDetails() async throws {
        let secret = "ping-response-secret"
        let transport = FakeTransport { request in
            self.response(request, status: 500, body: "{\"error\":\"\(secret)\"}")
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let error = await #expect(throws: DaemonClientError.httpStatus(500, ""), performing: {
            _ = try await client.ping()
        })
        #expect(error?.localizedDescription.contains(secret) != true)
    }

    @Test func testStopSendsExplicitBodyAndRejectsInvalidDecodedRequest() async throws {
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        try await client.stop(StopPolicy.request(instanceId: "one"))
        try await client.stop(StopPolicy.request(all: true, confirmed: true))
        #expect(transport.requests.count == 2)
        #expect(String(data: transport.requests[0].httpBody!, encoding: .utf8) == #"{"instanceId":"one"}"#)
        #expect(String(data: transport.requests[1].httpBody!, encoding: .utf8) == #"{"all":true}"#)

        let invalid = try JSONDecoder().decode(StopRequest.self, from: Data(#"{"instanceId":" "}"#.utf8))
        _ = await #expect(throws: StopPolicyError.self, performing: {
            try await client.stop(invalid)
        })
        let ambiguous = try JSONDecoder().decode(StopRequest.self, from: Data(#"{"instanceId":"one","all":true}"#.utf8))
        _ = await #expect(throws: StopPolicyError.ambiguousTarget, performing: {
            try await client.stop(ambiguous)
        })
        let unconfirmed = try JSONDecoder().decode(StopRequest.self, from: Data(#"{"all":true}"#.utf8))
        _ = await #expect(throws: StopPolicyError.confirmationRequired, performing: {
            try await client.stop(unconfirmed)
        })
        #expect(transport.requests.count == 2, "invalid stop must not perform network I/O")
    }

    @Test func testStartRequiresConfigAndDecodesFlattenedInstanceStatus() async throws {
        let transport = FakeTransport { request in
            #expect(request.url?.path == "/v1/start")
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8)
            #expect(body?.contains("\"runner\":\"llamacpp\"") == true)
            return self.response(request, body: #"{"instanceId":"new-id","state":"running","model":"org/model"}"#)
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let started = try await client.start(StartRequest(runner: "llamacpp", modelId: "org/model"))
        #expect((started.instanceId ?? "") == "new-id")
        #expect(started.state == .running)
    }

    @Test func testStartRejectsResponseWithoutInstanceID() async throws {
        let transport = FakeTransport { request in self.response(request, body: #"{"state":"running"}"#) }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let error = await #expect(throws: DaemonClientError.self, performing: {
            _ = try await client.start(StartRequest(runner: "llamacpp", modelId: "org/model"))
        })
        #expect(error?.localizedDescription.contains("instance ID") == true)
    }

    @Test func testConnectionFailureIsSurfacedWithoutTransportDetails() async throws {
        let transport = FakeTransport { _ in
            throw URLError(.notConnectedToInternet, userInfo: [NSLocalizedDescriptionKey: "secret-transport-detail"])
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
        let error = await #expect(throws: DaemonClientError.transportFailure, performing: {
            _ = try await client.listInstances()
        })
        #expect(error?.localizedDescription.contains("secret-transport-detail") == false)
        #expect(transport.requests.count == 1)
    }

    @Test func testAuthenticationFailureWithholdsResponseBodyAndSecret() async throws {
        let secret = "arbitrary-layered-secret"
        let transport = FakeTransport { request in
            self.response(request, status: 401, body: "{\"error\":\"bad token \(secret)\"}")
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, token: secret, transport: transport)
        let error = await #expect(throws: DaemonClientError.httpStatus(401, ""), performing: {
            _ = try await client.listInstances()
        })
        #expect(error?.localizedDescription.contains("HTTP 401") == true)
        #expect(error?.localizedDescription.contains(secret) == false)
        #expect(error?.localizedDescription.contains("bad token") == false)
        #expect(transport.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
    }

    @Test func testDaemonTransportDoesNotFollowRedirects() async throws {
        RedirectURLProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let transport = URLSessionHTTPTransport(session: session)
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            token: "daemon-secret",
            transport: transport
        )

        let redirectError = await #expect(throws: DaemonClientError.httpStatus(307, ""), performing: {
            _ = try await client.listInstances()
        })
        #expect(redirectError?.localizedDescription.contains("redirect-body-secret") == false)

        let startError = await #expect(throws: DaemonClientError.httpStatus(308, ""), performing: {
            _ = try await client.start(StartRequest(runner: "llamacpp", engineApiKey: "start-secret"))
        })
        #expect(startError?.localizedDescription.contains("start-secret") == false)

        #expect(RedirectURLProtocol.requests.map { $0.url?.absoluteString } == [
            "http://127.0.0.1:4242/v1/engines",
            "http://127.0.0.1:4242/v1/start"
        ])
        #expect(RedirectURLProtocol.requests.allSatisfy {
            $0.value(forHTTPHeaderField: "Authorization") == "Bearer daemon-secret"
        })
    }

    @Test func testAliasRoutesUseExactPathsEmptyStartBodyAndBearerToken() async throws {
        let secret = "daemon-token"
        let responseSecret = "response-secret"
        let transport = FakeTransport { request in
            switch request.url?.path {
            case "/v1/aliases/registered":
                return self.response(request, body: #"{"alias":"registered","sourceKind":"local","provider":"llamacpp","model":"org/model","servedName":"served","contextSize":8192,"engineApiKey":"\#(responseSecret)","source":"/tmp/Spinloop"}"#)
            case "/v1/aliases/registered/start":
                return self.response(request, body: #"{"instanceId":"new-id","state":"running","runner":"llamacpp","model":"org/model","servedName":"served","contextSize":8192,"logPath":"/tmp/private-log"}"#)
            default:
                return self.response(request, status: 404, body: #"{"error":"not found"}"#)
            }
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, token: secret, transport: transport)

        let metadata = try await client.aliasMetadata(alias: "registered")
        let started = try await client.startAlias(alias: "registered")

        #expect(metadata.alias == "registered")
        #expect(metadata.sourceKind == "local")
        #expect(metadata.provider == "llamacpp")
        #expect(metadata.model == "org/model")
        #expect(metadata.servedName == "served")
        #expect(metadata.contextSize == 8192)
        #expect(started.instanceId == "new-id")
        #expect(started.state == .running)
        #expect(started.runner == "llamacpp")
        #expect(started.model == "org/model")
        #expect(started.servedName == "served")
        #expect(started.contextSize == 8192)
        #expect(transport.requests.count == 2)
        #expect(transport.requests.map { $0.httpMethod } == ["GET", "POST"])
        #expect(transport.requests.map { $0.url?.path } == ["/v1/aliases/registered", "/v1/aliases/registered/start"])
        #expect(transport.requests[0].httpBody == nil)
        #expect(transport.requests[1].httpBody == Data("{}".utf8))
        #expect(transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
        #expect(transport.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
        #expect(transport.requests[1].value(forHTTPHeaderField: "Content-Type") == "application/json")
        let startBody = String(data: transport.requests[1].httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(!startBody.contains("engineApiKey"))
        #expect(!startBody.contains("source"))
        #expect(!startBody.contains("environment"))
        #expect(!startBody.contains(secret))
        let encodedMetadata = String(data: try JSONEncoder().encode(metadata), encoding: .utf8) ?? ""
        #expect(!encodedMetadata.contains(responseSecret))
        #expect(!encodedMetadata.contains("/tmp/Spinloop"))
    }

    @Test func testAliasPathValuesArePercentEncodedOverRemoteHTTPS() async throws {
        let secret = "remote-token"
        let transport = FakeTransport { request in
            self.response(request, body: #"{"alias":"registered","sourceKind":"remote","provider":"provider","model":"org/model"}"#)
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "https://daemon.example.com")!,
            tokenProvider: StaticDaemonTokenProvider(secret),
            transport: transport
        )

        _ = try await client.aliasMetadata(alias: "foo?bar#baz%qux")

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://daemon.example.com/v1/aliases/foo%3Fbar%23baz%25qux")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
        #expect(request.httpBody == nil)
    }

    @Test func testColonAndAtAliasesAreAcceptedAndPercentEncoded() async throws {
        let transport = FakeTransport { request in
            self.response(request, body: #"{"alias":"registered","sourceKind":"local","provider":"llamacpp","model":"org/model"}"#)
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "https://daemon.example.com")!,
            transport: transport
        )

        _ = try await client.aliasMetadata(alias: "foo:bar")
        _ = try await client.aliasMetadata(alias: "mailto:user@example.com")

        #expect(transport.requests.map { $0.url?.absoluteString } == [
            "https://daemon.example.com/v1/aliases/foo%3Abar",
            "https://daemon.example.com/v1/aliases/mailto%3Auser%40example.com"
        ])
    }

    @Test func testAliasStartRejectsMissingOrBlankInstanceID() async throws {
        for body in [#"{"state":"running"}"#, #"{"instanceId":" ","state":"running"}"#] {
            let transport = FakeTransport { request in self.response(request, body: body) }
            let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, transport: transport)
            let error = await #expect(throws: DaemonClientError.missingInstanceID, performing: {
                _ = try await client.startAlias(alias: "registered")
            })
            #expect(error?.localizedDescription.contains("instance ID") == true)
            #expect(transport.requests.count == 1)
        }
    }

    @Test func testInvalidAliasesFailBeforeTransportAndRedactValue() async throws {
        let secret = "alias-secret"
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let client = URLSessionDaemonClient(baseURL: URL(string: "http://127.0.0.1:4242")!, token: secret, transport: transport)
        let invalidAliases = [
            "", " ", "\t", "foo/bar", "foo\\bar", ".", "..", "-flag", "foo bar",
            "https://user:\(secret)@example.com/Spinloop", "http:user@example.com",
            "https:user@example.com", "HTTP:foo", "HTTPS:foo"
        ]

        for alias in invalidAliases {
            let metadataError = await #expect(throws: DaemonClientError.invalidAlias(""), performing: {
                _ = try await client.aliasMetadata(alias: alias)
            })
            #expect(metadataError?.localizedDescription.contains(secret) == false)
            let startError = await #expect(throws: DaemonClientError.invalidAlias(""), performing: {
                _ = try await client.startAlias(alias: alias)
            })
            #expect(startError?.localizedDescription.contains(secret) == false)
        }
        #expect(transport.requests.count == 0, "invalid aliases must not perform network I/O")
    }

    @Test func testAliasURLPreflightRejectsUserinfoAndRemotePlainHTTP() async throws {
        let secret = "url-secret"
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let invalidURLs = [
            "https://user:\(secret)@example.com",
            "http://user:\(secret)@127.0.0.1:4242",
            "ftp://127.0.0.1:4242"
        ]
        let remotePlainHTTPURLs = [
            "http://example.com:4242",
            "http://192.168.1.20:4242",
            "http://127.0.0.1.evil.example:4242"
        ]

        for value in invalidURLs {
            let client = URLSessionDaemonClient(baseURL: try #require(URL(string: value)), token: secret, transport: transport)
            let error = await #expect(throws: DaemonClientError.invalidURL(""), performing: {
                _ = try await client.aliasMetadata(alias: "registered")
            })
            #expect(error?.localizedDescription.contains(secret) == false)
            #expect(error?.localizedDescription.contains(value) == false)
        }
        for value in remotePlainHTTPURLs {
            let client = URLSessionDaemonClient(baseURL: try #require(URL(string: value)), token: secret, transport: transport)
            let error = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
                _ = try await client.aliasMetadata(alias: "registered")
            })
            #expect(error?.localizedDescription.contains("HTTPS") == true)
            #expect(error?.localizedDescription.contains(secret) == false)
            #expect(error?.localizedDescription.contains(value) == false)
        }

        let remoteClient = URLSessionDaemonClient(baseURL: URL(string: "http://example.com:4242")!, token: secret, transport: transport)
        let remoteError = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await remoteClient.startAlias(alias: "registered")
        })
        #expect(remoteError?.localizedDescription.contains("HTTPS") == true)
        #expect(remoteError?.localizedDescription.contains(secret) == false)
        #expect(transport.requests.count == 0, "invalid daemon URLs must not perform network I/O")
    }

    @Test func testRemotePlainHTTPIsRejectedForEveryDaemonOperation() async throws {
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://daemon.example.com:4242")!,
            tokenProvider: FailingTokenProvider(),
            transport: transport
        )

        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.listInstances()
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.ping()
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.status(instanceId: "one")
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.metrics(instanceId: "one")
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.logs(instanceId: "one")
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.logs(instanceId: "one", offset: 3)
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.start(StartRequest(runner: "llamacpp", modelId: "org/model"))
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.aliasMetadata(alias: "registered")
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            _ = try await client.startAlias(alias: "registered")
        })
        _ = await #expect(throws: DaemonClientError.remoteHTTPURL, performing: {
            try await client.stop(StopPolicy.request(instanceId: "one"))
        })

        #expect(transport.requests.isEmpty, "remote plain HTTP must not reach transport for any operation")
    }

    @Test func testAliasHTTPErrorWithholdsBodyAndSecret() async throws {
        let secret = "layered-alias-secret"
        let transport = FakeTransport { request in
            self.response(request, status: 400, body: "{\"error\":\"bad token \(secret) at https://user:pass@example.com\"}")
        }
        let client = URLSessionDaemonClient(baseURL: URL(string: "https://daemon.example.com")!, token: secret, transport: transport)
        let error = await #expect(throws: DaemonClientError.httpStatus(400, ""), performing: {
            _ = try await client.startAlias(alias: "registered")
        })
        #expect(error?.localizedDescription.contains("HTTP 400") == true)
        #expect(error?.localizedDescription.contains(secret) == false)
        #expect(error?.localizedDescription.contains("bad token") == false)
        #expect(error?.localizedDescription.contains("user:pass") == false)
        #expect(transport.requests.count == 1)
    }

    @Test func testPingAndAliasListUseDaemonRoutesAndDecodeVersion() async throws {
        let transport = FakeTransport { request in
            switch request.url?.path {
            case "/v1/ping":
                return self.response(request, body: #"{"status":"ok","version":"1.68.0"}"#)
            case "/v1/aliases":
                return self.response(request, body: #"{"aliases":[{"alias":"zeta","status":"ok","provider":"llamacpp"},{"alias":"broken","status":"missing"}]}"#)
            default:
                return self.response(request, status: 404, body: #"{"error":"not found"}"#)
            }
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            token: "daemon-secret",
            transport: transport
        )

        let ping = try await client.ping()
        let aliases = try await client.listAliases()

        #expect(ping.status == "ok")
        #expect(ping.version == "1.68.0")
        #expect(aliases.map(\.name) == ["zeta", "broken"])
        #expect(aliases.map(\.status) == ["ok", "missing"])
        #expect(transport.requests.map { $0.url?.path } == ["/v1/ping", "/v1/aliases"])
        for request in transport.requests {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer daemon-secret")
        }
    }

    @Test func testPingRejectsInvalidStatusAndAliasListFailuresAreSanitised() async throws {
        let invalidTransport = FakeTransport { request in
            self.response(request, body: #"{"status":"down","version":"1.68.0"}"#)
        }
        let invalidClient = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            transport: invalidTransport
        )
        _ = await #expect(throws: DaemonClientError.invalidResponse(""), performing: {
            _ = try await invalidClient.ping()
        })

        let secret = "alias-list-secret"
        let failingTransport = FakeTransport { request in
            self.response(request, status: 500, body: "{\"error\":\"\(secret)\"}")
        }
        let failingClient = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            transport: failingTransport
        )
        let error = await #expect(throws: DaemonClientError.httpStatus(500, ""), performing: {
            _ = try await failingClient.listAliases()
        })
        #expect(error?.localizedDescription.contains(secret) == false)
    }
}
