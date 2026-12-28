import Foundation

public enum MenuPresentation {
    public static let unavailable = "Unavailable"

    public static func state(_ instance: EngineInstance?) -> String {
        guard let instance else { return unavailable }
        return instance.state.rawValue.isEmpty ? unavailable : instance.state.rawValue
    }

    public static func identity(_ instance: EngineInstance?, _ metrics: EngineMetrics? = nil) -> String {
        let model = instance?.model ?? metrics?.modelId
        let runner = instance?.runner ?? metrics?.runner
        let servedName = instance?.servedName ?? metrics?.servedName
        let parts = [servedName, model, runner].compactMap { value -> String? in
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return value
        }
        return parts.isEmpty ? unavailable : parts.joined(separator: " · ")
    }

    public static func uptime(_ instance: EngineInstance?, _ metrics: EngineMetrics? = nil) -> String {
        let seconds = instance?.uptimeSeconds ?? metrics?.uptimeSeconds
        guard let seconds else { return unavailable }
        return duration(seconds)
    }

    public static func metricsLines(_ metrics: EngineMetrics?) -> [String] {
        guard let metrics else { return [] }
        var lines: [String] = []
        if let eta = metrics.promptEtaSeconds {
            lines.append("ETA: \(duration(Int(eta)))")
        }
        if let running = metrics.tokens?.running {
            lines.append("Requests in flight: \(running)")
        }
        if let generationTokens = metrics.tokens?.generationTokens {
            lines.append("Generation tokens: \(generationTokens)")
        }
        return lines
    }

    public static func duration(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainder = seconds % 60
        if hours > 0 {
            return String(format: "%dh %02dm %02ds", hours, minutes, remainder)
        }
        if minutes > 0 {
            return String(format: "%dm %02ds", minutes, remainder)
        }
        return "\(remainder)s"
    }
}
