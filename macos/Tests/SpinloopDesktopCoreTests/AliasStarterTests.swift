import Foundation
import XCTest
@testable import SpinloopDesktopCore

private final class StubCLIExecutor: CLIExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(URL, [String], [String: String])] = []
    var result: CLIResult = CLIResult(status: 0)
    var error: Error?

    var recordedCalls: [(URL, [String], [String: String])] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func execute(executable: URL, arguments: [String], environment: [String: String]) async throws -> CLIResult {
        lock.lock()
        calls.append((executable, arguments, environment))
        lock.unlock()
        if let error { throw error }
        return result
    }
}

private struct StubAliasResolver: AliasResolving {
    let request: StartRequest
    let error: Error?

    func resolve(alias: Alias, cli: URL, configDirectory: String, environment: [String: String]) async throws -> StartRequest {
        if let error { throw error }
        return request
    }
}

final class AliasStarterTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("AliasStarterTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory { try? FileManager.default.removeItem(at: temporaryDirectory) }
    }

    private func writeSpinloop(_ contents: String) throws -> URL {
        let url = temporaryDirectory.appendingPathComponent("Spinloop")
        try Data(contents.utf8).write(to: url)
        let config = try JSONSerialization.data(withJSONObject: ["aliases": ["registered": url.path]])
        try config.write(to: temporaryDirectory.appendingPathComponent("config.json"))
        return url
    }

    private func response(_ request: URLRequest, status: Int = 200, body: String) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    private func startWithLayeredResolver(
        source: URL,
        executor: StubCLIExecutor,
        transport: FakeTransport,
        environment: [String: String] = [:]
    ) async throws -> StartResponse {
        let starter = DaemonAliasStarter(
            resolver: SpinloopAliasResolver(executor: executor),
            transport: transport
        )
        return try await starter.start(
            alias: Alias(name: "registered", reference: source.path),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: temporaryDirectory.path,
            daemonURL: URL(string: "http://127.0.0.1:4599")!,
            environment: environment
        )
    }

    func testResolvedAliasSendsDeployConfigToConfiguredDaemonURL() async throws {
        let source = try writeSpinloop("""
        PROVIDER llamacpp
        MODEL org/model:Q8_0
        ALIAS friendly
        CONTEXT 128k
        PARALLEL 2
        PARAM ngl = 1
        """)
        let executor = StubCLIExecutor()
        let transport = FakeTransport { request in
            self.response(request, body: #"{"instanceId":"engine-7","state":"running","model":"org/model"}"#)
        }
        let starter = DaemonAliasStarter(
            resolver: SpinloopAliasResolver(executor: executor),
            transport: transport
        )
        let response = try await starter.start(
            alias: Alias(name: "registered", reference: source.path),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: temporaryDirectory.path,
            daemonURL: URL(string: "http://127.0.0.1:4599")!,
            environment: ["SPINLOOP_API_TOKEN": "secret"]
        )

        XCTAssertEqual(response.instanceId, "engine-7")
        XCTAssertEqual(executor.recordedCalls.count, 1)
        XCTAssertEqual(executor.recordedCalls[0].1, ["serve", source.path, "--dry-run"])
        XCTAssertEqual(executor.recordedCalls[0].2["SPINLOOP_CONFIG_DIR"], temporaryDirectory.path)
        XCTAssertEqual(transport.requests.count, 1)
        let request = transport.requests[0]
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:4599/v1/start")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        let body = try JSONDecoder().decode(StartRequest.self, from: request.httpBody!)
        XCTAssertEqual(body.runner, "llamacpp")
        XCTAssertEqual(body.modelId, "org/model")
        XCTAssertEqual(body.quant, "Q8_0")
        XCTAssertEqual(body.contextSize, 128_000)
        XCTAssertEqual(body.parallel, 2)
        XCTAssertEqual(body.servedModelName, "friendly")
        XCTAssertTrue(body.serveArgs?.contains("--n-gpu-layers") == true)
    }

    func testDotEnvOnlyTokenAuthenticatesDaemonStart() async throws {
        let source = try writeSpinloop("PROVIDER llamacpp\nMODEL org/model\n")
        let dotEnv = source.deletingLastPathComponent().appendingPathComponent(".env")
        try Data("SPINLOOP_API_TOKEN=dotenv-secret\n".utf8).write(to: dotEnv)
        let executor = StubCLIExecutor()
        let transport = FakeTransport { request in
            self.response(request, body: #"{"instanceId":"engine-dotenv","state":"running"}"#)
        }
        let response = try await startWithLayeredResolver(
            source: source,
            executor: executor,
            transport: transport
        )
        XCTAssertEqual(response.instanceId, "engine-dotenv")
        XCTAssertEqual(executor.recordedCalls[0].2["SPINLOOP_API_TOKEN"], "dotenv-secret")
        XCTAssertEqual(transport.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer dotenv-secret")
        let configText = String(decoding: try Data(contentsOf: temporaryDirectory.appendingPathComponent("config.json")), as: UTF8.self)
        XCTAssertFalse(configText.contains("dotenv-secret"))
    }

    func testENVOnlyTokenAuthenticatesDaemonStart() async throws {
        let source = try writeSpinloop("PROVIDER llamacpp\nMODEL org/model\nENV SPINLOOP_API_TOKEN=env-secret\n")
        let executor = StubCLIExecutor()
        let transport = FakeTransport { request in
            self.response(request, body: #"{"instanceId":"engine-env","state":"running"}"#)
        }
        let response = try await startWithLayeredResolver(
            source: source,
            executor: executor,
            transport: transport
        )
        XCTAssertEqual(response.instanceId, "engine-env")
        XCTAssertEqual(executor.recordedCalls[0].2["SPINLOOP_API_TOKEN"], "env-secret")
        XCTAssertEqual(transport.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer env-secret")
    }

    func testLayeredTokenAuthenticationFailureIsPropagatedWithoutLeakingToken() async throws {
        let source = try writeSpinloop("PROVIDER llamacpp\nMODEL org/model\n")
        let dotEnv = source.deletingLastPathComponent().appendingPathComponent(".env")
        try Data("SPINLOOP_API_TOKEN=dotenv-secret\n".utf8).write(to: dotEnv)
        let executor = StubCLIExecutor()
        let transport = FakeTransport { request in
            self.response(request, status: 401, body: #"{"error":"bad token dotenv-secret"}"#)
        }
        do {
            _ = try await startWithLayeredResolver(
                source: source,
                executor: executor,
                transport: transport
            )
            XCTFail("authentication failure was reported as success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("HTTP 401"))
            XCTAssertFalse(error.localizedDescription.contains("bad token"))
            XCTAssertFalse(error.localizedDescription.contains("dotenv-secret"))
        }
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer dotenv-secret")
    }

    func testAliasResolutionFailureSendsNoRequest() async throws {
        let source = try writeSpinloop("PROVIDER llamacpp\nMODEL org/model\n")
        try FileManager.default.removeItem(at: temporaryDirectory.appendingPathComponent("config.json"))
        let executor = StubCLIExecutor()
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let starter = DaemonAliasStarter(
            resolver: SpinloopAliasResolver(executor: executor),
            transport: transport
        )
        do {
            _ = try await starter.start(
                alias: Alias(name: "registered", reference: source.path),
                cli: URL(fileURLWithPath: "/fake/spinloop"),
                configDirectory: temporaryDirectory.path,
                daemonURL: URL(string: "http://127.0.0.1:4599")!,
                environment: [:]
            )
            XCTFail("alias resolution failure was reported as success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("not registered"))
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testProcessExitFailureIsGenericAndSendsNoRequest() async throws {
        let source = try writeSpinloop("PROVIDER llamacpp\nMODEL org/model\n")
        let cli = temporaryDirectory.appendingPathComponent("spinloop-failing")
        try Data("#!/bin/sh\nprintf 'daemon alias failed' >&2\nexit 7\n".utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let transport = FakeTransport { request in self.response(request, body: "{}") }
        let starter = DaemonAliasStarter(transport: transport)
        do {
            _ = try await starter.start(
                alias: Alias(name: "registered", reference: source.path),
                cli: cli,
                configDirectory: temporaryDirectory.path,
                daemonURL: URL(string: "http://127.0.0.1:4599")!,
                environment: ["PATH": "/bin:/usr/bin"]
            )
            XCTFail("process failure was reported as success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("exit status 7"))
            XCTAssertFalse(error.localizedDescription.contains("daemon alias failed"))
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testDaemonHTTPFailureIsPropagated() async throws {
        let transport = FakeTransport { request in
            self.response(request, status: 500, body: #"{"error":"daemon refused start"}"#)
        }
        let starter = DaemonAliasStarter(
            resolver: StubAliasResolver(request: StartRequest(runner: "llamacpp", modelId: "org/model"), error: nil),
            transport: transport
        )
        do {
            _ = try await starter.start(
                alias: Alias(name: "registered", reference: "/unused"),
                cli: URL(fileURLWithPath: "/fake/spinloop"),
                configDirectory: temporaryDirectory.path,
                daemonURL: URL(string: "http://127.0.0.1:4599")!,
                environment: [:]
            )
            XCTFail("HTTP failure was reported as success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("HTTP 500"))
            XCTAssertFalse(error.localizedDescription.contains("daemon refused start"))
        }
        XCTAssertEqual(transport.requests.count, 1)
    }
}
