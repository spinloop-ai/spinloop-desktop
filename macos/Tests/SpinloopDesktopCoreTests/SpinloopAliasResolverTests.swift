import Foundation
import XCTest
@testable import SpinloopDesktopCore

private struct ResolverCLIExecutor: CLIExecutor {
    let result: CLIResult

    init(result: CLIResult = CLIResult(status: 0)) {
        self.result = result
    }

    func execute(executable: URL, arguments: [String], environment: [String: String]) async throws -> CLIResult {
        result
    }
}

final class SpinloopAliasResolverTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("SpinloopAliasResolverTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryDirectory { try? FileManager.default.removeItem(at: temporaryDirectory) }
    }

    private func writeSource(_ contents: String, directory: URL? = nil) throws -> URL {
        let directory = directory ?? temporaryDirectory!
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("Spinloop")
        try Data(contents.utf8).write(to: source)
        let config = try JSONSerialization.data(withJSONObject: ["aliases": ["registered": source.path]])
        try config.write(to: temporaryDirectory.appendingPathComponent("config.json"))
        return source
    }

    private func resolve(_ source: URL, environment: [String: String] = [:]) async throws -> StartRequest {
        try await SpinloopAliasResolver(executor: ResolverCLIExecutor()).resolve(
            alias: Alias(name: "registered", reference: source.path),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: temporaryDirectory.path,
            environment: environment
        )
    }

    private func response(_ request: URLRequest, body: String = #"{"instanceId":"engine-test","state":"running"}"#) -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    func testAPIKeyBecomesEngineAPIKeyWithoutDuplicatingSecretInServeArgs() async throws {
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nPARAM api-key = test-engine-key\n")
        let transport = FakeTransport { request in self.response(request) }
        let starter = DaemonAliasStarter(
            resolver: SpinloopAliasResolver(executor: ResolverCLIExecutor()),
            transport: transport
        )
        _ = try await starter.start(
            alias: Alias(name: "registered", reference: source.path),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: temporaryDirectory.path,
            daemonURL: URL(string: "http://127.0.0.1:4599")!,
            environment: [:]
        )
        XCTAssertEqual(transport.requests.count, 1)
        let request = try JSONDecoder().decode(StartRequest.self, from: transport.requests[0].httpBody!)
        XCTAssertEqual(request.engineApiKey, "test-engine-key")
        XCTAssertFalse(request.serveArgs?.contains("test-engine-key") == true)
        XCTAssertFalse(request.serveArgs?.contains("--api-key") == true)
    }

    func testAPIKeyFilePathIsPreservedWithoutReadingOrWritingASecret() async throws {
        let keyPath = temporaryDirectory.appendingPathComponent("private-engine-key").path
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nPARAM api-key-file = \(keyPath)\n")
        let request = try await resolve(source)
        XCTAssertNil(request.engineApiKey)
        XCTAssertEqual(request.serveArgs, ["--api-key-file", keyPath])
        XCTAssertFalse(FileManager.default.fileExists(atPath: keyPath))
    }

    func testHuggingFaceTokenFailsClosedWithoutRequestOrSecretInError() async throws {
        for parameter in ["hf-token", "hft"] {
            let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nPARAM \(parameter) = hf-secret-placeholder\n")
            let transport = FakeTransport { request in self.response(request) }
            let starter = DaemonAliasStarter(
                resolver: SpinloopAliasResolver(executor: ResolverCLIExecutor()),
                transport: transport
            )
            var caught: Error?
            do {
                _ = try await starter.start(
                    alias: Alias(name: "registered", reference: source.path),
                    cli: URL(fileURLWithPath: "/fake/spinloop"),
                    configDirectory: temporaryDirectory.path,
                    daemonURL: URL(string: "http://127.0.0.1:4599")!,
                    environment: [:]
                )
            } catch {
                caught = error
            }
            XCTAssertTrue(caught != nil, "credential was not rejected for \(parameter)")
            XCTAssertTrue(caught?.localizedDescription.contains("hf-token") == true)
            XCTAssertFalse(caught?.localizedDescription.contains("hf-secret-placeholder") == true)
            XCTAssertTrue(transport.requests.isEmpty, "credential failure must not send a start request")
        }
    }

    func testAPIKeyForRunnerWithoutKeyFileSupportFailsClosed() async throws {
        let source = try writeSource("PROVIDER vllm\nMODEL org/model\nPARAM api-key = vllm-secret-placeholder\n")
        var caught: Error?
        do {
            _ = try await resolve(source)
        } catch {
            caught = error
        }
        XCTAssertTrue(caught != nil)
        XCTAssertTrue(caught?.localizedDescription.contains("vllm") == true)
        XCTAssertTrue(caught?.localizedDescription.contains("api-key") == true)
        XCTAssertFalse(caught?.localizedDescription.contains("vllm-secret-placeholder") == true)
    }

    func testCredentialBearingCLIFailureDoesNotExposeSecret() async throws {
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nPARAM api-key = cli-secret-placeholder\n")
        let executor = ResolverCLIExecutor(result: CLIResult(
            status: 1,
            standardOutput: "llama-server --api-key cli-secret-placeholder"
        ))
        var caught: Error?
        do {
            _ = try await SpinloopAliasResolver(executor: executor).resolve(
                alias: Alias(name: "registered", reference: source.path),
                cli: URL(fileURLWithPath: "/fake/spinloop"),
                configDirectory: temporaryDirectory.path,
                environment: [:]
            )
        } catch {
            caught = error
        }
        XCTAssertTrue(caught != nil)
        XCTAssertTrue(caught?.localizedDescription.contains("withheld") == true)
        XCTAssertFalse(caught?.localizedDescription.contains("cli-secret-placeholder") == true)
    }

    func testAbsolutePresetPathIsUsedAbsolutely() async throws {
        let sourceDirectory = temporaryDirectory.appendingPathComponent("nested-source")
        let preset = temporaryDirectory.appendingPathComponent("shared-absolute.ini")
        try Data("[friendly]\nhf = org/absolute:Q8_0\nctx-size = 32k\n".utf8).write(to: preset)
        let source = try writeSource("PROVIDER llamacpp\nALIAS friendly\nPRESET \(preset.path)\n", directory: sourceDirectory)
        let request = try await resolve(source)
        XCTAssertEqual(request.modelId, "org/absolute")
        XCTAssertEqual(request.quant, "Q8_0")
        XCTAssertEqual(request.contextSize, 32_000)
    }

    func testRelativePresetPathResolvesBesideSpinloop() async throws {
        let sourceDirectory = temporaryDirectory.appendingPathComponent("relative-source")
        let presetDirectory = sourceDirectory.appendingPathComponent("presets")
        try FileManager.default.createDirectory(at: presetDirectory, withIntermediateDirectories: true)
        try Data("[friendly]\nhf = org/relative:Q4_0\n".utf8).write(to: presetDirectory.appendingPathComponent("relative.ini"))
        let source = try writeSource("PROVIDER llamacpp\nALIAS friendly\nPRESET ./presets/relative.ini\n", directory: sourceDirectory)
        let request = try await resolve(source)
        XCTAssertEqual(request.modelId, "org/relative")
        XCTAssertEqual(request.quant, "Q4_0")
    }

    func testEnvironmentPrecedenceChangesModelQuantAndServeArguments() async throws {
        let source = try writeSource("""
        PROVIDER llamacpp
        MODEL $MODEL_REF
        CONTEXT $CONTEXT_REF
        PARAM ngl = $NGL
        ENV NGL=9
        """)
        let dotEnv = source.deletingLastPathComponent().appendingPathComponent(".env")
        try Data("MODEL_REF=org/from-dotenv:Q4_0\nCONTEXT_REF=32k\nCONTEXT_REF=64k\nNGL=1\n".utf8).write(to: dotEnv)
        let request = try await resolve(source, environment: [
            "MODEL_REF": "org/from-process:Q8_0",
            "NGL": "2"
        ])
        XCTAssertEqual(request.modelId, "org/from-process")
        XCTAssertEqual(request.quant, "Q8_0")
        XCTAssertEqual(request.contextSize, 64_000)
        XCTAssertEqual(request.serveArgs, ["--n-gpu-layers", "9"])
    }

    func testRunnerSpecificKeysAreNotCanonicalisedAcrossDialects() async throws {
        let cases: [(provider: String, contextSize: Int?, expected: [String])] = [
            ("llamacpp", 4_096, []),
            ("vllm", nil, ["-c", "4096"]),
            ("mtplx", nil, ["-c", "4096"])
        ]
        for testCase in cases {
            let source = try writeSource("PROVIDER \(testCase.provider)\nMODEL org/model\nPARAM c = 4096\n")
            let request = try await resolve(source)
            XCTAssertEqual(request.contextSize, testCase.contextSize, testCase.provider)
            XCTAssertEqual(request.serveArgs, testCase.expected, testCase.provider)
        }
    }

    func testRunnerSpecificBooleanRenderingMatchesServeDialects() async throws {
        let cases: [(provider: String, value: Bool, expected: [String])] = [
            ("llamacpp", false, []),
            ("llamacpp", true, ["--verbose"]),
            ("vllm", false, ["--verbose", "false"]),
            ("vllm", true, ["--verbose", "true"]),
            ("mtplx", false, ["--verbose", "false"]),
            ("mtplx", true, ["--verbose", "true"])
        ]
        for testCase in cases {
            let source = try writeSource("PROVIDER \(testCase.provider)\nMODEL org/model\nPARAM verbose = \(testCase.value)\n")
            let request = try await resolve(source)
            XCTAssertEqual(request.serveArgs, testCase.expected, "\(testCase.provider) verbose=\(testCase.value)")
        }
    }
}
