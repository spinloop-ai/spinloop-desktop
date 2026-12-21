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
        guard let metrics else {
            return ["Metrics: \(unavailable)"]
        }
        var lines: [String] = []
        lines.append("Speed: \(metrics.speed.map { String(format: "%.1f tokens/s", $0) } ?? unavailable)")
        lines.append("Prompt: \(metrics.promptProgress.map { String(format: "%.0f%%", $0) } ?? unavailable)")
        lines.append("ETA: \(metrics.promptEtaSeconds.map { duration(Int($0)) } ?? unavailable)")
        lines.append("CPU: \(metrics.cpu?.utilization.map { String(format: "%.0f%%", $0) } ?? unavailable)")
        lines.append("Memory: \(memoryLine(metrics.memory))")
        lines.append("Requests in flight: \(metrics.tokens?.running.map(String.init) ?? unavailable)")
        lines.append("Generation tokens: \(metrics.tokens?.generationTokens.map(String.init) ?? unavailable)")
        if let gpus = metrics.gpus, !gpus.isEmpty {
            for gpu in gpus {
                let name = gpu.name ?? (gpu.index.map { "GPU \($0)" } ?? unavailable)
                let utilization = gpu.utilization.map { "\($0)%" } ?? unavailable
                lines.append("\(name): \(utilization)")
            }
        } else {
            lines.append("GPU: \(unavailable)")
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

    private static func memoryLine(_ memory: MemoryStat?) -> String {
        guard let memory, let used = memory.used, let total = memory.total, total > 0 else {
            return unavailable
        }
        let percent = Double(used) / Double(total) * 100
        return String(format: "%.1f GB / %.1f GB (%.0f%%)", byteValue(used), byteValue(total), percent)
    }

    private static func byteValue(_ bytes: Int) -> Double {
        Double(bytes) / (1024 * 1024 * 1024)
    }
}
