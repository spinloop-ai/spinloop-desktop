import Foundation
import XCTest
@testable import SpinloopDesktopCore

private final class PolicyCLIExecutor: CLIExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []

    var calls: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func execute(executable: URL, arguments: [String], environment: [String: String]) async throws -> CLIResult {
        lock.lock()
        recorded.append(arguments)
        lock.unlock()
        return CLIResult(status: 0)
    }
}

private final class PresetRequestRecorder: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var recorded: [URLRequest] = []

    static func reset() {
        lock.lock()
        recorded = []
        lock.unlock()
    }

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return recorded.count
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "preset.invalid"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        Self.recorded.append(request)
        Self.lock.unlock()
        guard let url = request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("[friendly]\nhf = org/model\n".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class CredentialPolicyTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("CredentialPolicyTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        PresetRequestRecorder.reset()
    }

    override func tearDownWithError() throws {
        PresetRequestRecorder.reset()
        if let temporaryDirectory { try? FileManager.default.removeItem(at: temporaryDirectory) }
    }

    private func writeAlias(_ contents: String, dotEnv: String? = nil) throws -> URL {
        let source = temporaryDirectory.appendingPathComponent("Spinloop")
        try Data(contents.utf8).write(to: source)
        let config = try JSONSerialization.data(withJSONObject: ["aliases": ["registered": source.path]])
        try config.write(to: temporaryDirectory.appendingPathComponent("config.json"))
        let dotEnvURL = temporaryDirectory.appendingPathComponent(".env")
        if let dotEnv {
            try Data(dotEnv.utf8).write(to: dotEnvURL)
        } else {
            try? FileManager.default.removeItem(at: dotEnvURL)
        }
        return source
    }

    private func response(_ request: URLRequest) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(#"{"instanceId":"engine-test","state":"running"}"#.utf8), response)
    }

    private func resolve(
        _ source: URL,
        executor: PolicyCLIExecutor,
        environment: [String: String] = [:],
        session: URLSession = .shared
    ) async throws -> StartRequest {
        try await SpinloopAliasResolver(executor: executor, session: session).resolve(
            alias: Alias(name: "registered", reference: source.path),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: temporaryDirectory.path,
            environment: environment
        )
    }

    private func start(
        _ source: URL,
        executor: PolicyCLIExecutor,
        transport: FakeTransport,
        environment: [String: String] = [:],
        session: URLSession = .shared
    ) async throws -> StartResponse {
        let starter = DaemonAliasStarter(
            resolver: SpinloopAliasResolver(executor: executor, session: session),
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

    func testAPISpellingsAreCanonicalisedForParamAndPreset() async throws {
        let spellings = ["api-key", "api_key", "apiKey", "apikey"]
        for (index, spelling) in spellings.enumerated() {
            let secret = "param-\(index)-secret"
            let source = try writeAlias("PROVIDER llamacpp\nMODEL org/model\nPARAM \(spelling) = \(secret)\n")
            let request = try await resolve(source, executor: PolicyCLIExecutor())
            XCTAssertEqual(request.engineApiKey, secret, spelling)
            XCTAssertFalse(request.serveArgs?.contains(secret) == true, spelling)
            XCTAssertFalse(request.serveArgs?.contains("--api-key") == true, spelling)

            let preset = temporaryDirectory.appendingPathComponent("preset-\(index).ini")
            try Data("[friendly]\nhf = org/model\n\(spelling) = \(secret)\n".utf8).write(to: preset)
            let presetSource = try writeAlias("PROVIDER llamacpp\nALIAS friendly\nPRESET \(preset.path)\n")
            let presetRequest = try await resolve(presetSource, executor: PolicyCLIExecutor())
            XCTAssertEqual(presetRequest.engineApiKey, secret, "preset \(spelling)")
            XCTAssertFalse(presetRequest.serveArgs?.contains(secret) == true, "preset \(spelling)")
            XCTAssertFalse(presetRequest.serveArgs?.contains("--api-key") == true, "preset \(spelling)")
        }
    }

    func testAPISpellingsInEnvironmentLayersFailClosed() async throws {
        for layer in ["dotenv", "ENV"] {
            for (index, spelling) in ["api-key", "api_key", "apiKey", "apikey"].enumerated() {
                let secret = "environment-\(layer)-\(index)-secret"
                let contents = layer == "ENV"
                    ? "PROVIDER llamacpp\nMODEL org/model\nENV \(spelling)=\(secret)\n"
                    : "PROVIDER llamacpp\nMODEL org/model\n"
                let source = try writeAlias(contents, dotEnv: layer == "dotenv" ? "\(spelling)=\(secret)\n" : nil)
                let executor = PolicyCLIExecutor()
                let transport = FakeTransport { request in self.response(request) }
                var caught: Error?
                do {
                    _ = try await start(source, executor: executor, transport: transport)
                } catch {
                    caught = error
                }
                XCTAssertNotNil(caught, "\(layer) \(spelling)")
                XCTAssertFalse(caught?.localizedDescription.contains(secret) == true, "\(layer) \(spelling)")
                XCTAssertTrue(executor.calls.isEmpty, "credential reached CLI for \(layer) \(spelling)")
                XCTAssertTrue(transport.requests.isEmpty, "credential reached daemon for \(layer) \(spelling)")
            }
        }
    }

    func testAPIKeyFileSpellingsRenderOneCanonicalFlag() async throws {
        for (index, spelling) in ["api-key-file", "api_key_file", "apiKeyFile", "apikeyfile"].enumerated() {
            let path = temporaryDirectory.appendingPathComponent("key-\(index)").path
            let source = try writeAlias("PROVIDER llamacpp\nMODEL org/model\nPARAM \(spelling) = \(path)\n")
            let request = try await resolve(source, executor: PolicyCLIExecutor())
            XCTAssertEqual(request.serveArgs, ["--api-key-file", path], spelling)
            XCTAssertNil(request.engineApiKey, spelling)
        }
    }

    func testDaemonTokenReferencesAreRejectedBeforeDeploymentOrPresetIO() async throws {
        let secret = "authorization-only-secret"
        let cases = [
            ("model", "PROVIDER llamacpp\nMODEL $SPINLOOP_API_TOKEN\n", nil),
            ("param", "PROVIDER llamacpp\nMODEL org/model\nPARAM note = $SPINLOOP_API_TOKEN\n", nil),
            ("preset", "PROVIDER llamacpp\nMODEL org/model\nPRESET https://preset.invalid/$SPINLOOP_API_TOKEN\n", nil),
            ("braced-preset", "PROVIDER llamacpp\nMODEL org/model\nPRESET https://preset.invalid/${SPINLOOP_API_TOKEN}\n", nil),
            ("indirect", "PROVIDER llamacpp\nMODEL $OTHER\n", "OTHER=$SPINLOOP_API_TOKEN\n"),
            ("env-copy", "PROVIDER llamacpp\nMODEL org/model\nENV COPY=$SPINLOOP_API_TOKEN\n", nil)
        ]
        for (name, contents, dotEnv) in cases {
            PresetRequestRecorder.reset()
            let source = try writeAlias(contents, dotEnv: dotEnv)
            let executor = PolicyCLIExecutor()
            let transport = FakeTransport { request in self.response(request) }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [PresetRequestRecorder.self]
            let session = URLSession(configuration: configuration)
            var caught: Error?
            do {
                _ = try await start(
                    source,
                    executor: executor,
                    transport: transport,
                    environment: ["SPINLOOP_API_TOKEN": secret],
                    session: session
                )
            } catch {
                caught = error
            }
            session.invalidateAndCancel()
            XCTAssertNotNil(caught, name)
            XCTAssertTrue(caught?.localizedDescription.contains("Authorization") == true, name)
            XCTAssertFalse(caught?.localizedDescription.contains(secret) == true, name)
            XCTAssertTrue(executor.calls.isEmpty, "token reference reached CLI for \(name)")
            XCTAssertTrue(transport.requests.isEmpty, "token reference reached daemon for \(name)")
            XCTAssertEqual(PresetRequestRecorder.requestCount, 0, "token reference reached preset for \(name)")
        }
    }

    func testParamCredentialsFailBeforePresetRequest() async throws {
        for (provider, parameter) in [("llamacpp", "hft"), ("vllm", "apiKey")] {
            PresetRequestRecorder.reset()
            let secret = "\(provider)-preset-independent-secret"
            let source = try writeAlias("PROVIDER \(provider)\nMODEL org/model\nPRESET https://preset.invalid/preset.ini\nPARAM \(parameter) = \(secret)\n")
            let executor = PolicyCLIExecutor()
            let transport = FakeTransport { request in self.response(request) }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [PresetRequestRecorder.self]
            let session = URLSession(configuration: configuration)
            var caught: Error?
            do {
                _ = try await start(source, executor: executor, transport: transport, session: session)
            } catch {
                caught = error
            }
            session.invalidateAndCancel()
            XCTAssertNotNil(caught, "\(provider) \(parameter)")
            XCTAssertFalse(caught?.localizedDescription.contains(secret) == true)
            XCTAssertTrue(executor.calls.isEmpty)
            XCTAssertTrue(transport.requests.isEmpty)
            XCTAssertEqual(PresetRequestRecorder.requestCount, 0, "preset fetched for \(provider) \(parameter)")
        }
    }
}
