import Foundation
import SpinloopDesktopCore

/// Runs an AppleScript through `osascript` as discrete arguments. The typed
/// terminal command is a single AppleScript string argument, never a shell
/// command line built from daemon-supplied text.
public protocol HarnessTerminalRunning: Sendable {
    func run(script: [String]) throws
}

public struct OSAScriptHarnessTerminalRunner: HarnessTerminalRunning {
    public init() {}

    public func run(script: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = script
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw HarnessLaunchError.terminalLaunchFailed
        }
    }
}

public enum HarnessLaunchError: Error, LocalizedError {
    case terminalLaunchFailed
    case noLaunchableEngine

    public var errorDescription: String? {
        switch self {
        case .terminalLaunchFailed:
            return "Could not open a terminal for the harness launch."
        case .noLaunchableEngine:
            return "The engine is not running or does not report enough data to launch a harness."
        }
    }
}

/// Builds the AppleScript for a new terminal window running the given shell
/// command, and resolves the terminal program from override and environment.
public enum HarnessLauncher {
    public static func script(program: TerminalProgram, command: String) -> [String] {
        switch program {
        case .terminalApp:
            return [
                "-e", "tell application \"Terminal\" to do script \"\(appleScriptEscape(command))\""
            ]
        case .iTerm2:
            return [
                "-e", "tell application \"iTerm\" to activate",
                "-e", "tell application \"iTerm\" to create window with default profile",
                "-e", "tell application \"iTerm\" to tell current session of current window to write text \"\(appleScriptEscape(command))\" & return"
            ]
        }
    }

    public static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
