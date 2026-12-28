import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

@Suite struct HarnessLauncherTests {
    @Test func testTerminalAppScriptOpensNewWindowAndRunsCommand() {
        let script = HarnessLauncher.script(program: .terminalApp, command: "'spinloop' 'harness' 'open'")
        #expect(script == [
            "-e", "tell application \"Terminal\" to do script \"'spinloop' 'harness' 'open'\""
        ])
    }

    @Test func testITermScriptCreatesNewWindowAndWritesCommand() {
        let script = HarnessLauncher.script(program: .iTerm2, command: "'spinloop' 'harness' 'open'")
        #expect(script.contains { $0.contains("tell application \"iTerm\" to activate") })
        #expect(script.contains { $0.contains("tell application \"iTerm\" to create window with default profile") })
        #expect(script.contains { $0.contains("tell current session of current window to write text \"'spinloop' 'harness' 'open'\" & return") })
    }

    @Test func testAppleScriptEscapingKeepsCommandInsideString() {
        #expect(HarnessLauncher.appleScriptEscape("say \"hi\" \\ done") == "say \\\"hi\\\" \\\\ done")
    }
}
