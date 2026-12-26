import Foundation
import Testing
@testable import SpinloopDesktopCore

private final class AliasStarterTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private let handler: (URLRequest) throws -> (Data, URLResponse)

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

@Suite
final class AliasStarterTests {
    private let temporaryDirectory: URL

    init() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("AliasStarterTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    private func response(_ request: URLRequest, status: Int = 200, body: String) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    private func client(baseURL: String = "http://127.0.0.1:4599", token: String? = nil, transport: any HTTPTransport) -> URLSessionDaemonClient {
        URLSessionDaemonClient(
            baseURL: URL(string: baseURL)!,
            token: token,
            transport: transport
        )
    }

    @Test func testAliasStartSendsOnlyAliasNameAndEmptyObject() async throws {
        let transport = AliasStarterTransport { request in
            self.response(request, body: #"{"instanceId":"engine-7","state":"running"}"#)
        }
        let starter = DaemonAliasStarter(client: client(token: "daemon-secret", transport: transport))
        let alias = Alias(
            name: "registered",
            reference: "/tmp/private/Spinloop?token=source-secret"
        )

        let response = try await starter.start(alias: alias)

        #expect(response.instanceId == "engine-7")
        #expect(transport.requests.count == 1)
        let request = try #require(transport.requests.first)
        #expect(request.url?.path == "/v1/aliases/registered/start")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer daemon-secret")
        let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(body.isEmpty || body == "{}", "alias start must have an empty body")
        for forbidden in [alias.reference, "source-secret", "daemon-secret", "engineApiKey", "environment", "serveArgs", "runner", "model"] {
            #expect(!body.contains(forbidden), "alias start leaked \(forbidden)")
        }
        #expect(request.url?.absoluteString.contains("source-secret") != true)
        #expect(request.url?.absoluteString.contains("daemon-secret") != true)
    }

    @Test func testAliasStartDoesNotExecuteReferenceAsCLI() async throws {
        let marker = temporaryDirectory.appendingPathComponent("cli-invoked")
        let cli = temporaryDirectory.appendingPathComponent("spinloop")
        let script = "#!/bin/sh\nprintf invoked > '\(marker.path)'\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let transport = AliasStarterTransport { request in
            self.response(request, body: #"{"instanceId":"engine-no-cli","state":"running"}"#)
        }
        let starter = DaemonAliasStarter(client: client(transport: transport))

        _ = try await starter.start(alias: Alias(name: "registered", reference: cli.path))

        #expect(!FileManager.default.fileExists(atPath: marker.path), "the app invoked the alias reference as a process")
        #expect(transport.requests.count == 1)
    }

    @Test func testRemotePlainHTTPIsRejectedBeforeTransport() async throws {
        let transport = AliasStarterTransport { request in
            self.response(request, body: #"{"instanceId":"should-not-start","state":"running"}"#)
        }
        let starter = DaemonAliasStarter(
            client: client(baseURL: "http://daemon.example.com:4242", token: "remote-secret", transport: transport)
        )

        let error = await #expect(throws: DaemonClientError.self, performing: {
            _ = try await starter.start(alias: Alias(name: "registered", reference: "/tmp/Spinloop"))
        })
        #expect(error?.localizedDescription.contains("daemon.example.com") == false)
        #expect(error?.localizedDescription.contains("remote-secret") == false)
        #expect(transport.requests.isEmpty, "invalid remote endpoint reached the transport")
    }

    @Test func testAuthenticationFailureIsSanitised() async throws {
        let secret = "daemon-secret"
        let transport = AliasStarterTransport { request in
            self.response(request, status: 401, body: #"{"error":"bad token daemon-secret"}"#)
        }
        let starter = DaemonAliasStarter(client: client(token: secret, transport: transport))

        let error = await #expect(throws: DaemonClientError.self, performing: {
            _ = try await starter.start(alias: Alias(name: "registered", reference: "/tmp/Spinloop"))
        })
        #expect(error?.localizedDescription.contains("HTTP 401") == true)
        #expect(error?.localizedDescription.contains("bad token") == false)
        #expect(error?.localizedDescription.contains(secret) == false)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
    }

    @Test func testMissingInstanceIDIsRejected() async throws {
        let transport = AliasStarterTransport { request in
            self.response(request, body: #"{"state":"running"}"#)
        }
        let starter = DaemonAliasStarter(client: client(transport: transport))

        let error = await #expect(throws: DaemonClientError.self, performing: {
            _ = try await starter.start(alias: Alias(name: "registered", reference: "/tmp/Spinloop"))
        })
        #expect(error?.localizedDescription.contains("instance ID") == true)
    }
}
