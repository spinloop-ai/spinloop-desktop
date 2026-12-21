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

private final class RecordingResolverCLIExecutor: CLIExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var environments: [[String: String]] = []
    private var arguments: [[String]] = []
    var onExecute: (() throws -> Void)?

    func execute(executable: URL, arguments: [String], environment: [String: String]) async throws -> CLIResult {
        lock.lock()
        environments.append(environment)
        self.arguments.append(arguments)
        lock.unlock()
        try onExecute?()
        return CLIResult(status: 0)
    }

    var recordedEnvironments: [[String: String]] {
        lock.lock()
        defer { lock.unlock() }
        return environments
    }

    var recordedArguments: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return arguments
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
        for provider in ["llamacpp", "vllm", "mtplx"] {
            for parameter in ["hf-token", "hft"] {
                let source = try writeSource("PROVIDER \(provider)\nMODEL org/model\nPARAM \(parameter) = hf-secret-placeholder\n")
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
                XCTAssertTrue(caught != nil, "credential was not rejected for \(provider) \(parameter)")
                XCTAssertTrue(caught?.localizedDescription.contains("hf-token") == true)
                XCTAssertFalse(caught?.localizedDescription.contains("hf-secret-placeholder") == true)
                XCTAssertTrue(transport.requests.isEmpty, "credential failure must not send a start request for \(provider) \(parameter)")
            }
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

    func testProductionProcessFailureWithholdsCredentialOutput() async throws {
        let cases = [
            (parameter: "api-key", stream: "stdout"),
            (parameter: "api-key", stream: "stderr")
        ]
        for testCase in cases {
            let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nPARAM \(testCase.parameter) = production-secret-placeholder\n")
            let cli = temporaryDirectory.appendingPathComponent("spinloop-\(testCase.stream)-failure")
            let redirection = testCase.stream == "stderr" ? " >&2" : ""
            let script = "#!/bin/sh\nprintf '%s\\n' 'production-secret-placeholder'\(redirection)\nexit 7\n"
            try Data(script.utf8).write(to: cli)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
            var caught: Error?
            do {
                _ = try await SpinloopAliasResolver().resolve(
                    alias: Alias(name: "registered", reference: source.path),
                    cli: cli,
                    configDirectory: temporaryDirectory.path,
                    environment: ["PATH": "/bin:/usr/bin"]
                )
            } catch {
                caught = error
            }
            XCTAssertTrue(caught != nil, "production CLI failure was not propagated for \(testCase.stream)")
            XCTAssertTrue(caught?.localizedDescription.contains("withheld") == true)
            XCTAssertFalse(caught?.localizedDescription.contains("production-secret-placeholder") == true)
        }
    }

    func testSensitiveEnvironmentFailureDoesNotExposeSecret() async throws {
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\n")
        let cli = temporaryDirectory.appendingPathComponent("spinloop-sensitive-environment-failure")
        let script = "#!/bin/sh\nprintf '%s\\n' 'production-secret-placeholder'\nexit 7\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        var caught: Error?
        do {
            _ = try await SpinloopAliasResolver().resolve(
                alias: Alias(name: "registered", reference: source.path),
                cli: cli,
                configDirectory: temporaryDirectory.path,
                environment: ["PATH": "/bin:/usr/bin", "SPINLOOP_API_TOKEN": "production-secret-placeholder"]
            )
        } catch {
            caught = error
        }
        XCTAssertTrue(caught != nil)
        XCTAssertTrue(caught?.localizedDescription.contains("withheld") == true)
        XCTAssertFalse(caught?.localizedDescription.contains("production-secret-placeholder") == true)
    }

    func testArbitrarySecretOnlyProcessOutputIsNotExposed() async throws {
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\n")
        let cli = temporaryDirectory.appendingPathComponent("spinloop-arbitrary-secret-failure")
        let script = "#!/bin/sh\nprintf '%s\\n' 'azure-secret-placeholder' >&2\nexit 7\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        var caught: Error?
        do {
            _ = try await SpinloopAliasResolver().resolve(
                alias: Alias(name: "registered", reference: source.path),
                cli: cli,
                configDirectory: temporaryDirectory.path,
                environment: ["PATH": "/bin:/usr/bin", "AZURE_REGION": "azure-secret-placeholder"]
            )
        } catch {
            caught = error
        }
        XCTAssertTrue(caught != nil)
        XCTAssertTrue(caught?.localizedDescription.contains("exit status 7") == true)
        XCTAssertTrue(caught?.localizedDescription.contains("withheld") == true)
        XCTAssertFalse(caught?.localizedDescription.contains("azure-secret-placeholder") == true)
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

    func testMalformedENVErrorsDoNotExposeValuesOrRunCLI() async throws {
        let malformedValues = [
            "secret-placeholder${UNTERMINATED",
            "secret-placeholder${HF_TOKEN:+x}",
            "secret-placeholder${1BAD}"
        ]
        for malformed in malformedValues {
            let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nENV HF_TOKEN=\(malformed)\n")
            let executor = RecordingResolverCLIExecutor()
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
            XCTAssertTrue(caught?.localizedDescription.contains("ENV HF_TOKEN") == true)
            XCTAssertFalse(caught?.localizedDescription.contains("secret-placeholder") == true)
            XCTAssertFalse(caught?.localizedDescription.contains(malformed) == true)
            XCTAssertTrue(executor.recordedEnvironments.isEmpty, "malformed ENV reached process execution")
        }
    }

    func testDotEnvDerivedValueErrorDoesNotExposeValue() async throws {
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/model\nCONTEXT $CONTEXT_REF\n")
        let rawValue = "secret-placeholder${UNTERMINATED"
        let dotEnv = source.deletingLastPathComponent().appendingPathComponent(".env")
        try Data("CONTEXT_REF=\(rawValue)\n".utf8).write(to: dotEnv)
        var caught: Error?
        do {
            _ = try await resolve(source)
        } catch {
            caught = error
        }
        XCTAssertTrue(caught != nil)
        XCTAssertTrue(caught?.localizedDescription.contains("CONTEXT") == true)
        XCTAssertFalse(caught?.localizedDescription.contains("secret-placeholder") == true)
        XCTAssertFalse(caught?.localizedDescription.contains(rawValue) == true)
    }

    func testDryRunUsesLayeredEnvironmentAndExplicitConfigDirectory() async throws {
        let source = try writeSource("""
        PROVIDER llamacpp
        MODEL $MODEL_REF
        PARAM ngl = $NGL
        PARAM config-dir = $SPINLOOP_CONFIG_DIR
        ENV NGL=9
        ENV SPINLOOP_CONFIG_DIR=/env
        """)
        let dotEnv = source.deletingLastPathComponent().appendingPathComponent(".env")
        try Data("MODEL_REF=org/from-dotenv:Q4_0\nNGL=1\nSPINLOOP_CONFIG_DIR=/dotenv\n".utf8).write(to: dotEnv)
        let executor = RecordingResolverCLIExecutor()
        let request = try await SpinloopAliasResolver(executor: executor).resolve(
            alias: Alias(name: "registered", reference: source.path),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: temporaryDirectory.path,
            environment: ["NGL": "2", "SPINLOOP_CONFIG_DIR": "/process"]
        )

        XCTAssertEqual(executor.recordedEnvironments.count, 1)
        let dryRunEnvironment = executor.recordedEnvironments[0]
        XCTAssertEqual(dryRunEnvironment["MODEL_REF"], "org/from-dotenv:Q4_0")
        XCTAssertEqual(dryRunEnvironment["NGL"], "9")
        XCTAssertEqual(dryRunEnvironment["SPINLOOP_CONFIG_DIR"], temporaryDirectory.path)
        XCTAssertEqual(request.modelId, "org/from-dotenv")
        XCTAssertEqual(request.quant, "Q4_0")
        XCTAssertEqual(request.serveArgs, ["--n-gpu-layers", "9", "--config-dir", temporaryDirectory.path])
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

    func testVLLMContextUsesMaxModelLenAndFiltersRawPresetValue() async throws {
        let preset = temporaryDirectory.appendingPathComponent("vllm-context.ini")
        try Data("[friendly]\nhf = org/model\nmax-model-len = 4096\n".utf8).write(to: preset)
        let cases: [(context: String, expected: Int)] = [("CONTEXT 32k\n", 32_000), ("", 4_096)]
        for testCase in cases {
            let source = try writeSource("PROVIDER vllm\nALIAS friendly\n\(testCase.context)PRESET \(preset.path)\n")
            let request = try await resolve(source)
            XCTAssertEqual(request.contextSize, testCase.expected)
            XCTAssertFalse(request.serveArgs?.contains("--max-model-len") == true)
            XCTAssertFalse(request.serveArgs?.contains("4096") == true)
        }
    }

    func testVLLMDoesNotTreatLlamaCppContextKeyAsContext() async throws {
        let source = try writeSource("PROVIDER vllm\nMODEL org/model\nPARAM ctx-size = 4096\n")
        let request = try await resolve(source)
        XCTAssertNil(request.contextSize)
        XCTAssertEqual(request.serveArgs, ["--ctx-size", "4096"])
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

    func testLayeredHuggingFaceCredentialsFailBeforeCLIAndDaemonRequest() async throws {
        for layer in ["ENV", "dotenv"] {
            let secret = "layered-\(layer)-hf-secret"
            let sourceDirectory = temporaryDirectory.appendingPathComponent("layered-\(layer)")
            let contents = layer == "ENV"
                ? "PROVIDER llamacpp\nMODEL org/model\nENV hft=\(secret)\n"
                : "PROVIDER llamacpp\nMODEL org/model\n"
            let source = try writeSource(contents, directory: sourceDirectory)
            if layer == "dotenv" {
                try Data("HF_TOKEN=\(secret)\n".utf8).write(to: sourceDirectory.appendingPathComponent(".env"))
            }
            let executor = RecordingResolverCLIExecutor()
            let transport = FakeTransport { request in self.response(request) }
            let starter = DaemonAliasStarter(
                resolver: SpinloopAliasResolver(executor: executor),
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
            XCTAssertNotNil(caught, layer)
            XCTAssertTrue(caught?.localizedDescription.contains("hf-token") == true, layer)
            XCTAssertFalse(caught?.localizedDescription.contains(secret) == true, layer)
            XCTAssertTrue(executor.recordedArguments.isEmpty, "unsupported credential reached CLI for \(layer)")
            XCTAssertTrue(transport.requests.isEmpty, "unsupported credential reached daemon for \(layer)")
        }
    }

    func testSupportedPresetAPIKeyIsMappedWithoutServeArgsDisclosure() async throws {
        let preset = temporaryDirectory.appendingPathComponent("credential-preset.ini")
        try Data("[friendly]\nhf = org/model\napi-key = preset-engine-secret\n".utf8).write(to: preset)
        let source = try writeSource("PROVIDER llamacpp\nALIAS friendly\nPRESET \(preset.path)\n")
        let request = try await resolve(source)
        XCTAssertEqual(request.engineApiKey, "preset-engine-secret")
        XCTAssertFalse(request.serveArgs?.contains("preset-engine-secret") == true)
        XCTAssertFalse(request.serveArgs?.contains("--api-key") == true)
    }

    func testSourceChangeDuringProductionDryRunPreventsDeployment() async throws {
        let source = try writeSource("PROVIDER llamacpp\nMODEL org/original\n")
        let log = temporaryDirectory.appendingPathComponent("dry-run-arguments")
        let cli = temporaryDirectory.appendingPathComponent("fake-cli")
        let script = "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(log.path)'\nprintf 'PROVIDER llamacpp\\nMODEL org/changed\\n' > '\(source.path)'\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let transport = FakeTransport { request in self.response(request) }
        let starter = DaemonAliasStarter(transport: transport)
        var caught: Error?
        do {
            _ = try await starter.start(
                alias: Alias(name: "registered", reference: source.path),
                cli: cli,
                configDirectory: temporaryDirectory.path,
                daemonURL: URL(string: "http://127.0.0.1:4599")!,
                environment: ["PATH": "/bin:/usr/bin"]
            )
        } catch {
            caught = error
        }
        XCTAssertNotNil(caught)
        XCTAssertTrue(caught?.localizedDescription.contains("changed") == true)
        let arguments = try String(contentsOf: log, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        XCTAssertEqual(arguments, ["serve", source.path, "--dry-run"])
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testPresetChangeDuringProductionDryRunPreventsDeployment() async throws {
        let preset = temporaryDirectory.appendingPathComponent("changing-preset.ini")
        let original = "[friendly]\nhf = org/original\n"
        try Data(original.utf8).write(to: preset)
        let source = try writeSource("PROVIDER llamacpp\nALIAS friendly\nPRESET \(preset.path)\n")
        let executor = RecordingResolverCLIExecutor()
        executor.onExecute = {
            try Data("[friendly]\nhf = org/changed\n".utf8).write(to: preset)
        }
        let transport = FakeTransport { request in self.response(request) }
        let starter = DaemonAliasStarter(
            resolver: SpinloopAliasResolver(executor: executor),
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
        XCTAssertNotNil(caught)
        XCTAssertTrue(caught?.localizedDescription.contains("changed") == true)
        XCTAssertEqual(executor.recordedArguments, [["serve", source.path, "--dry-run"]])
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testRelativeAliasReferenceUsesSpinloopWorkingDirectoryRule() async throws {
        let originalDirectory = FileManager.default.currentDirectoryPath
        let workingDirectory = temporaryDirectory.appendingPathComponent("working-directory")
        let configDirectory = temporaryDirectory.appendingPathComponent("different-config-directory")
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        let source = workingDirectory.appendingPathComponent("Spinloop")
        try Data("PROVIDER llamacpp\nMODEL org/relative-alias\n".utf8).write(to: source)
        let config = try JSONSerialization.data(withJSONObject: ["aliases": ["registered": "Spinloop"]])
        try config.write(to: configDirectory.appendingPathComponent("config.json"))
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(workingDirectory.path))
        defer { _ = FileManager.default.changeCurrentDirectoryPath(originalDirectory) }

        let request = try await SpinloopAliasResolver(executor: ResolverCLIExecutor()).resolve(
            alias: Alias(name: "registered", reference: "Spinloop"),
            cli: URL(fileURLWithPath: "/fake/spinloop"),
            configDirectory: configDirectory.path,
            environment: [:]
        )
        XCTAssertEqual(request.modelId, "org/relative-alias")
    }
}
