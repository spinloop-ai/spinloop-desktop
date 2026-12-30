import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite struct HarnessLaunchTests {
    private func instance(
        state: EngineState = .running,
        runner: String? = "llamacpp",
        model: String? = "org/model",
        servedName: String? = nil,
        contextSize: Int? = nil,
        engine: EngineEndpoint? = EngineEndpoint(port: 9931)
    ) -> EngineInstance {
        EngineInstance(
            instanceId: "one",
            state: state,
            runner: runner,
            model: model,
            servedName: servedName,
            contextSize: contextSize,
            engine: engine
        )
    }

    @Test func testLocalEngineUsesLoopbackAndDefaultPath() {
        let launch = HarnessLaunch.make(instance: instance())
        #expect(launch == HarnessLaunch(
            provider: "llamacpp",
            model: "org/model",
            baseURL: "http://127.0.0.1:9931/v1",
            contextSize: nil
        ))
    }

    @Test func testServedNameWinsAndContextIsIncluded() {
        let launch = HarnessLaunch.make(instance: instance(servedName: "my-model", contextSize: 32768))
        #expect(launch?.model == "my-model")
        #expect(launch?.contextSize == 32768)
        #expect(launch?.command(executable: "/opt/homebrew/bin/spinloop") == "'/opt/homebrew/bin/spinloop' 'harness' 'add' '-p' 'llamacpp' '-m' 'my-model' '-u' 'http://127.0.0.1:9931/v1' '-c' '32768' && '/opt/homebrew/bin/spinloop' 'harness' 'open'")
    }

    @Test func testRemoteEndpointUsesReportedHostAndPath() {
        let launch = HarnessLaunch.make(instance: instance(engine: EngineEndpoint(host: "node.example.com", port: 8000, path: "/v1")))
        #expect(launch?.baseURL == "http://node.example.com:8000/v1")
    }

    @Test func testMetricsSupplyModelAndContextWhenInstanceLacksThem() {
        let launch = HarnessLaunch.make(
            instance: instance(runner: nil, model: nil, contextSize: nil),
            metrics: EngineMetrics(runner: "omlx", servedName: "served", contextSize: 4096)
        )
        #expect(launch?.provider == "omlx")
        #expect(launch?.model == "served")
        #expect(launch?.contextSize == 4096)
    }

    @Test func testMissingRunnerFallsBackToOpenAICompatible() {
        let launch = HarnessLaunch.make(instance: instance(runner: nil))
        #expect(launch?.provider == "openai-compatible")
    }

    @Test func testNonRunningAndMissingDataProduceNoLaunch() {
        #expect(HarnessLaunch.make(instance: instance(state: .stopped)) == nil)
        #expect(HarnessLaunch.make(instance: instance(state: .crashed)) == nil)
        #expect(HarnessLaunch.make(instance: instance(engine: EngineEndpoint(host: "node.example.com"))) == nil)
        #expect(HarnessLaunch.make(instance: instance(engine: nil)) == nil)
        #expect(HarnessLaunch.make(instance: instance(model: nil, servedName: nil)) == nil)
        #expect(HarnessLaunch.make(instance: instance(model: "  ", servedName: " ")) == nil)
    }

    @Test func testLineBreaksInDaemonValuesProduceNoLaunch() {
        #expect(HarnessLaunch.make(instance: instance(model: "bad\nmodel")) == nil)
        #expect(HarnessLaunch.make(instance: instance(engine: EngineEndpoint(host: "bad\nhost", port: 9931))) == nil)
    }

    @Test func testCommandQuotesValuesWithQuotesAndSpaces() {
        let launch = HarnessLaunch.make(instance: instance(model: "my 'model'", servedName: nil))
        #expect(launch?.command(executable: "spinloop").contains("'my '\\''model'\\'''") == true)
    }

    @Test func testNonPositiveContextIsOmitted() {
        #expect(HarnessLaunch.make(instance: instance(contextSize: 0))?.contextSize == nil)
    }

    @Test func testIPv6HostIsBracketedAndPathGainsLeadingSlash() {
        let launch = HarnessLaunch.make(instance: instance(engine: EngineEndpoint(host: "::1", port: 9931, path: "v1")))
        #expect(launch?.baseURL == "http://[::1]:9931/v1")
    }

    @Test func testBracketedIPv6HostIsNotDoubleBracketed() {
        let launch = HarnessLaunch.make(instance: instance(engine: EngineEndpoint(host: "[::1]", port: 9931)))
        #expect(launch?.baseURL == "http://[::1]:9931/v1")
    }
}

@Suite struct TerminalProgramTests {
    @Test func testOverrideWinsOverEnvironment() {
        #expect(TerminalProgram.resolve(override: "iTerm2", environment: ["TERM_PROGRAM": "Apple_Terminal"]) == .iTerm2)
        #expect(TerminalProgram.resolve(override: "Terminal", environment: ["TERM_PROGRAM": "iTerm.app"]) == .terminalApp)
    }

    @Test func testEnvironmentDetectionOrder() {
        #expect(TerminalProgram.resolve(override: nil, environment: ["TERM_PROGRAM": "iTerm.app"]) == .iTerm2)
        #expect(TerminalProgram.resolve(override: nil, environment: ["LC_TERMINAL": "iTerm2"]) == .iTerm2)
        #expect(TerminalProgram.resolve(override: nil, environment: ["TERM_PROGRAM": "Apple_Terminal"]) == .terminalApp)
        #expect(TerminalProgram.resolve(override: nil, environment: ["LC_TERMINAL": "Apple_Terminal"]) == .terminalApp)
        #expect(TerminalProgram.resolve(override: nil, environment: ["TERM_PROGRAM": "iTerm.app", "LC_TERMINAL": "Apple_Terminal"]) == .iTerm2)
    }

    @Test func testInvalidOverrideFallsThroughToEnvironmentDetection() {
        #expect(TerminalProgram.resolve(override: "WezTerm", environment: ["TERM_PROGRAM": "iTerm.app"]) == .iTerm2)
        #expect(TerminalProgram.resolve(override: "WezTerm", environment: [:]) == .terminalApp)
    }

    @Test func testUndetectedFallsBackToTerminalApp() {
        #expect(TerminalProgram.resolve(override: nil, environment: [:]) == .terminalApp)
        #expect(TerminalProgram.resolve(override: nil, environment: ["TERM_PROGRAM": "vscode", "LC_TERMINAL": "WezTerm"]) == .terminalApp)
        #expect(TerminalProgram.resolve(override: "  ", environment: [:]) == .terminalApp)
    }

    @Test func testOverrideParsing() {
        #expect(TerminalProgram.parseOverride(nil) == .auto)
        #expect(TerminalProgram.parseOverride("  ") == .auto)
        #expect(TerminalProgram.parseOverride("iTerm") == .program(.iTerm2))
        #expect(TerminalProgram.parseOverride("ITERM2.APP") == .program(.iTerm2))
        #expect(TerminalProgram.parseOverride("Apple_Terminal") == .program(.terminalApp))
        #expect(TerminalProgram.parseOverride("Terminal.app") == .program(.terminalApp))
        if case .invalid = TerminalProgram.parseOverride("WezTerm") {
            // Expected: unrecognised overrides are invalid.
        } else {
            Issue.record("unrecognised terminal override must fail")
        }
    }
}
