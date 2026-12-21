import Foundation
import XCTest
@testable import SpinloopDesktopCore

final class LayeredDaemonTokenProviderTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("LayeredDaemonTokenProviderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory { try? FileManager.default.removeItem(at: temporaryDirectory) }
    }

    private func writeAlias(_ name: String = "registered", environment: String? = nil) throws -> URL {
        let source = temporaryDirectory.appendingPathComponent("Spinloop-\(name)")
        var contents = "PROVIDER llamacpp\nMODEL org/model\n"
        if let environment { contents += "ENV SPINLOOP_API_TOKEN=\(environment)\n" }
        try Data(contents.utf8).write(to: source)
        let config = try JSONSerialization.data(withJSONObject: ["aliases": [name: source.path]])
        try config.write(to: temporaryDirectory.appendingPathComponent("config.json"))
        return source
    }

    private func response(_ request: URLRequest, body: String) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    func testDotEnvTokenAuthenticatesStartListMetricsAndStop() async throws {
        let source = try writeAlias()
        try Data("SPINLOOP_API_TOKEN=dotenv-secret\n".utf8).write(to: source.deletingLastPathComponent().appendingPathComponent(".env"))
        let provider = LayeredDaemonTokenProvider(environment: [:], configDirectory: temporaryDirectory.path)
        let transport = FakeTransport { request in
            switch request.url?.path {
            case "/v1/start":
                return self.response(request, body: #"{"instanceId":"one","state":"running"}"#)
            case "/v1/engines":
                return self.response(request, body: #"{"instances":[{"instanceId":"one","state":"running"}]}"#)
            case "/v1/engines/one/metrics":
                return self.response(request, body: "{}")
            case "/v1/stop":
                return self.response(request, body: "{}")
            default:
                return self.response(request, body: "{}")
            }
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            tokenProvider: provider,
            transport: transport
        )
        _ = try await client.start(StartRequest(runner: "llamacpp", modelId: "org/model"))
        _ = try await client.listInstances()
        _ = try await client.metrics(instanceId: "one")
        try await client.stop(StopPolicy.request(instanceId: "one"))

        XCTAssertEqual(transport.requests.count, 4)
        for request in transport.requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer dotenv-secret")
            if let body = request.httpBody {
                XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("dotenv-secret"))
            }
        }
    }

    func testENVTokenOverridesProcessAndDotEnvForRequestTimeProvider() async throws {
        let source = try writeAlias(environment: "env-secret")
        try Data("SPINLOOP_API_TOKEN=dotenv-secret\n".utf8).write(to: source.deletingLastPathComponent().appendingPathComponent(".env"))
        let provider = LayeredDaemonTokenProvider(
            environment: ["SPINLOOP_API_TOKEN": "process-secret"],
            configDirectory: temporaryDirectory.path
        )
        let token = try await provider.token()
        XCTAssertEqual(token, "env-secret")
    }

    func testInvalidCredentialLayersFailBeforeDaemonRequest() async throws {
        for layer in ["dotenv", "ENV"] {
            let secret = "invalid-\(layer)-credential"
            let source: URL
            if layer == "dotenv" {
                source = try writeAlias()
                try Data("SPINLOOP_API_TOKEN=valid-secret\nHF_TOKEN=\(secret)\n".utf8).write(to: source.deletingLastPathComponent().appendingPathComponent(".env"))
            } else {
                source = try writeAlias(environment: "valid-secret")
                let existing = try Data(contentsOf: source)
                try (existing + Data("ENV hft=\(secret)\n".utf8)).write(to: source)
                try? FileManager.default.removeItem(at: source.deletingLastPathComponent().appendingPathComponent(".env"))
            }
            let provider = LayeredDaemonTokenProvider(environment: [:], configDirectory: temporaryDirectory.path)
            let transport = FakeTransport { request in
                self.response(request, body: #"{"instances":[]}"#)
            }
            let client = URLSessionDaemonClient(
                baseURL: URL(string: "http://127.0.0.1:4242")!,
                tokenProvider: provider,
                transport: transport
            )
            do {
                _ = try await client.listInstances()
                XCTFail("invalid credential layer authenticated a daemon request")
            } catch {
                XCTAssertEqual(error as? DaemonClientError, .tokenResolutionFailed, layer)
                XCTAssertFalse(error.localizedDescription.contains(secret), layer)
            }
            XCTAssertTrue(transport.requests.isEmpty, layer)
        }
    }

    func testProcessOnlyInvalidCredentialFailsBeforeDaemonRequest() async throws {
        let provider = LayeredDaemonTokenProvider(
            environment: ["SPINLOOP_API_TOKEN": "valid-secret", "HF_TOKEN": "invalid-process-secret"],
            configDirectory: temporaryDirectory.path
        )
        let transport = FakeTransport { request in
            self.response(request, body: #"{"instances":[]}"#)
        }
        let client = URLSessionDaemonClient(
            baseURL: URL(string: "http://127.0.0.1:4242")!,
            tokenProvider: provider,
            transport: transport
        )
        do {
            _ = try await client.listInstances()
            XCTFail("invalid process credential authenticated a daemon request")
        } catch {
            XCTAssertEqual(error as? DaemonClientError, .tokenResolutionFailed)
            XCTAssertFalse(error.localizedDescription.contains("invalid-process-secret"))
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testDifferentAliasTokensAreAmbiguousUnlessOneIsSelected() async throws {
        // Use separate directories so each alias has its own adjacent .env.
        let alphaDirectory = temporaryDirectory.appendingPathComponent("alpha")
        let betaDirectory = temporaryDirectory.appendingPathComponent("beta")
        try FileManager.default.createDirectory(at: alphaDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: betaDirectory, withIntermediateDirectories: true)
        let alpha = alphaDirectory.appendingPathComponent("Spinloop")
        let beta = betaDirectory.appendingPathComponent("Spinloop")
        try Data("PROVIDER llamacpp\nMODEL org/alpha\n".utf8).write(to: alpha)
        try Data("PROVIDER llamacpp\nMODEL org/beta\n".utf8).write(to: beta)
        try Data("SPINLOOP_API_TOKEN=alpha-secret\n".utf8).write(to: alphaDirectory.appendingPathComponent(".env"))
        try Data("SPINLOOP_API_TOKEN=beta-secret\n".utf8).write(to: betaDirectory.appendingPathComponent(".env"))
        let config = try JSONSerialization.data(withJSONObject: ["aliases": ["alpha": alpha.path, "beta": beta.path]])
        try config.write(to: temporaryDirectory.appendingPathComponent("config.json"))
        let provider = LayeredDaemonTokenProvider(environment: [:], configDirectory: temporaryDirectory.path)

        do {
            _ = try await provider.token()
            XCTFail("different alias tokens were guessed")
        } catch {
            XCTAssertEqual(error as? DaemonClientError, .ambiguousToken)
        }
        provider.select(alias: Alias(name: "beta", reference: beta.path))
        let selectedToken = try await provider.token()
        XCTAssertEqual(selectedToken, "beta-secret")
    }
}
