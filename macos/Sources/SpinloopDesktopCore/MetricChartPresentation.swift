import Foundation

public enum MetricChartUnit: String, Codable, Equatable, Sendable {
    case percent = "percent"
    case tokensPerSecond = "tokensPerSecond"
}

/// One current gauge and its optional retained-history series. `nil` samples
/// are gaps, not zero readings; `maximum` is the drawing scale for the series.
public struct MetricChartRow: Codable, Equatable, Sendable {
    public let label: String
    public let current: Double?
    public let currentText: String?
    public let samples: [Double?]
    public let maximum: Double
    public let unit: MetricChartUnit

    public init(
        label: String,
        current: Double?,
        currentText: String?,
        samples: [Double?],
        maximum: Double,
        unit: MetricChartUnit
    ) {
        self.label = label
        self.current = current
        self.currentText = currentText
        self.samples = samples
        self.maximum = maximum
        self.unit = unit
    }
}

public enum MetricChartPresentation {
    public static func rows(_ metrics: EngineMetrics?) -> [MetricChartRow] {
        let metrics = metrics ?? EngineMetrics()
        let history = metrics.history ?? []
        var rows: [MetricChartRow] = [
            percentRow(label: "CPU", current: metrics.cpu?.utilization, samples: history.map { $0.cpu }),
            percentRow(label: "Memory", current: memoryPercent(metrics.memory), samples: history.map { $0.memoryPercent })
        ]

        let currentGPUIndexes = (metrics.gpus ?? []).map { $0.index ?? 0 }
        let historyGPUIndexes = history.flatMap { sample -> [Int] in
            guard let gpus = sample.gpus else { return [] }
            return gpus.map { $0.index }
        }
        let gpuIndexes = Set(currentGPUIndexes + historyGPUIndexes)
        if gpuIndexes.isEmpty {
            rows.append(percentRow(label: "GPU", current: nil, samples: []))
        } else {
            for index in gpuIndexes.sorted() {
                let currentGPU = metrics.gpus?.first { ($0.index ?? 0) == index }
                let utilizationSamples = history.map { sample -> Double? in
                    guard let gpu = sample.gpus?.first(where: { $0.index == index }) else { return nil }
                    return Double(gpu.utilization)
                }
                rows.append(percentRow(
                    label: "GPU \(index)",
                    current: gpuUtilization(currentGPU),
                    samples: utilizationSamples
                ))
                let memorySamples = history.map { sample in
                    sample.gpus?.first { $0.index == index }?.memoryPercent
                }
                let currentMemory = gpuMemoryPercent(currentGPU)
                if currentMemory != nil || memorySamples.contains(where: { $0 != nil }) {
                    rows.append(percentRow(
                        label: "GPU \(index) memory",
                        current: currentMemory,
                        samples: memorySamples
                    ))
                }
            }
        }

        let speedSamples = history.map { $0.speed }
        let speedMaximum = max(1, metrics.speed ?? 0, speedSamples.compactMap { $0 }.max() ?? 0)
        rows.append(MetricChartRow(
            label: "Speed",
            current: metrics.speed,
            currentText: metrics.speed.map { String(format: "%.1f tokens/s", $0) },
            samples: speedSamples,
            maximum: speedMaximum,
            unit: .tokensPerSecond
        ))
        rows.append(percentRow(label: "Prompt", current: metrics.promptProgress, samples: history.map { $0.prompt }))
        return rows.filter { row in
            row.current != nil || row.samples.contains { sample in sample != nil }
        }
    }

    /// Resource rows replace the corresponding textual lines in the menu;
    /// token counters, ETA, and other status lines remain textual.
    public static func isResourceMetricLine(_ line: String) -> Bool {
        ["Speed:", "Prompt:", "CPU:", "Memory:", "GPU"].contains { line.hasPrefix($0) }
    }

    private static func percentRow(label: String, current: Double?, samples: [Double?]) -> MetricChartRow {
        MetricChartRow(
            label: label,
            current: current,
            currentText: current.map { String(format: "%.0f%%", $0) },
            samples: samples,
            maximum: 100,
            unit: .percent
        )
    }

    private static func memoryPercent(_ memory: MemoryStat?) -> Double? {
        guard let memory, let total = memory.total, total > 0, let used = memory.used else { return nil }
        return Double(used) / Double(total) * 100
    }

    private static func gpuUtilization(_ gpu: GpuStat?) -> Double? {
        guard let gpu, let utilization = gpu.utilization else { return nil }
        return Double(utilization)
    }

    private static func gpuMemoryPercent(_ gpu: GpuStat?) -> Double? {
        guard let gpu, let total = gpu.memoryTotal, total > 0, let used = gpu.memoryUsed else { return nil }
        return Double(used) / Double(total) * 100
    }
}
