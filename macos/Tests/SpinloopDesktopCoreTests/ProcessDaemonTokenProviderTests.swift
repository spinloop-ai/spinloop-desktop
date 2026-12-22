import Foundation
import Testing
@testable import SpinloopDesktopCore

private final class ProcessTokenTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []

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
        let body: String
        switch request.url?.path {
        case "/v1/engines":
            body = #"{"instances":[{"instanceId":"one","state":"running"}]}"#
        case "/v1/engines/one/metrics", "/v1/stop":
            body = "{}"
        default:
            body = "{}"
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

@Suite
struct ProcessDaemonTokenProviderTests {
    @Test func testProcessTokenAuthenticatesListMetricsAndStop() async throws {
        let provider = ProcessDaemonTokenProvider(environment: [
            "SPINLOOP_API_TOKEN": "process-secret",
            "HF_TOKEN": "engine-secret"
        ])
        let transport = ProcessTokenTransport()
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            tokenProvider: provider,
            transport: transport
        )

        _ = try await client.listInstances()
        _ = try await client.metrics(instanceId: "one")
        try await client.stop(StopPolicy.request(instanceId: "one"))

        #expect(transport.requests.count == 3)
        for request in transport.requests {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer process-secret")
            if let body = request.httpBody {
                let text = String(decoding: body, as: UTF8.self)
                #expect(!text.contains("process-secret"))
                #expect(!text.contains("engine-secret"))
            }
        }
    }

    @Test func testSpinloopFilesAndOtherCredentialsAreIgnored() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ProcessDaemonTokenProviderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Spinloop")
        try Data("PROVIDER llamacpp\nMODEL org/model\nENV SPINLOOP_API_TOKEN=env-secret\n".utf8).write(to: source)
        try Data("SPINLOOP_API_TOKEN=dotenv-secret\nHF_TOKEN=dotenv-engine-secret\n".utf8).write(to: directory.appendingPathComponent(".env"))
        let config = directory.appendingPathComponent("config.json")
        let configText = #"{"aliases":{"registered":"/tmp/private/Spinloop"}}"#
        try Data(configText.utf8).write(to: config)

        let provider = ProcessDaemonTokenProvider(environment: [
            "SPINLOOP_API_TOKEN": "process-secret",
            "HF_TOKEN": "process-engine-secret"
        ])
        let token = try await provider.token()
        #expect(token == "process-secret")
        #expect(try String(contentsOf: config, encoding: .utf8) == configText)

        let withoutProcessToken = ProcessDaemonTokenProvider(environment: [:])
        let missingToken = try await withoutProcessToken.token()
        #expect(missingToken == nil)
    }

    @Test func testEmptyProcessTokenIsTreatedAsMissing() async throws {
        let provider = ProcessDaemonTokenProvider(environment: [
            "SPINLOOP_API_TOKEN": "",
            "HF_TOKEN": "engine-secret"
        ])
        let token = try await provider.token()
        #expect(token == nil)
    }
}
