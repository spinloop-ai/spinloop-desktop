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

    /// Resource percentages use Spinloop's utilisation thresholds. Prompt
    /// progress and generation speed retain the neutral chart colour.
    public var usesUtilisationThresholds: Bool {
        unit == .percent && label != "Prompt"
    }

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
    /// Machine-level rows from every reported engine's metrics, in menu
    /// order. Current host figures are host-wide, so the first engine that
    /// reports them supplies the gauge. Retained histories merge by
    /// timestamp: each timestamp appears once, taking the first non-nil host
    /// field across engines, so overlapping and disjoint windows both
    /// contribute. Engine-specific history fields are not host readings and
    /// are not carried into the merge.
    public static func machineRows(_ metricsList: [EngineMetrics?]) -> [MetricChartRow] {
        let metrics = metricsList.compactMap { $0 }
        let history = mergedHistory(metrics)

        var rows: [MetricChartRow] = [
            percentRow(
                label: "CPU",
                current: metrics.lazy.compactMap { $0.cpu?.utilization }.first,
                samples: history.map { $0.cpu }
            ),
            percentRow(
                label: "Memory",
                current: metrics.lazy.compactMap { memoryPercent($0.memory) }.first,
                samples: history.map { $0.memoryPercent }
            )
        ]

        let currentGPUs = metrics.first(where: { !($0.gpus ?? []).isEmpty })?.gpus ?? []
        let currentGPUIndexes = currentGPUs.map { $0.index ?? 0 }
        let historyGPUIndexes = history.flatMap { sample -> [Int] in
            guard let gpus = sample.gpus else { return [] }
            return gpus.map { $0.index }
        }
        let gpuIndexes = Set(currentGPUIndexes + historyGPUIndexes)
        for index in gpuIndexes.sorted() {
            let currentGPU = currentGPUs.first { ($0.index ?? 0) == index }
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

        return rows.filter { row in
            row.current != nil || row.samples.contains { sample in sample != nil }
        }
    }

    /// One engine's own chart rows: generation speed and prompt progress.
    /// Host figures belong to the machine section, not to any engine.
    public static func engineRows(_ metrics: EngineMetrics?) -> [MetricChartRow] {
        let metrics = metrics ?? EngineMetrics()
        let history = metrics.history ?? []
        let speedSamples = history.map { $0.speed }
        let speedMaximum = max(1, metrics.speed ?? 0, speedSamples.compactMap { $0 }.max() ?? 0)
        let rows: [MetricChartRow] = [
            MetricChartRow(
                label: "Speed",
                current: metrics.speed,
                currentText: metrics.speed.map { String(format: "%.1f tokens/s", $0) },
                samples: speedSamples,
                maximum: speedMaximum,
                unit: .tokensPerSecond
            ),
            percentRow(label: "Prompt", current: metrics.promptProgress, samples: history.map { $0.prompt })
        ]
        return rows.filter { row in
            row.current != nil || row.samples.contains { sample in sample != nil }
        }
    }

    private static func mergedHistory(_ metrics: [EngineMetrics]) -> [HistorySample] {
        var byTime: [Int64: HistorySample] = [:]
        for metrics in metrics {
            for sample in metrics.history ?? [] {
                if var existing = byTime[sample.time] {
                    if existing.cpu == nil { existing.cpu = sample.cpu }
                    if existing.memoryPercent == nil { existing.memoryPercent = sample.memoryPercent }
                    if existing.gpus == nil { existing.gpus = sample.gpus }
                    byTime[sample.time] = existing
                } else {
                    byTime[sample.time] = HistorySample(
                        time: sample.time,
                        cpu: sample.cpu,
                        memoryPercent: sample.memoryPercent,
                        gpus: sample.gpus
                    )
                }
            }
        }
        return byTime.values.sorted { $0.time < $1.time }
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