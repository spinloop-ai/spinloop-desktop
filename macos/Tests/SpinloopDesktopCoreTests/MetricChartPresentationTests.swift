import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
struct MetricChartPresentationTests {
    @Test func testHistoryDecodesContractKeys() throws {
        let data = Data(#"{"state":"stopped","history":[{"t":1,"c":10,"m":20,"s":3.5,"p":40,"g":[{"i":0,"u":50,"m":60}]}]}"#.utf8)
        let metrics = try JSONDecoder().decode(EngineMetrics.self, from: data)
        let sample = try #require(metrics.history?.first)
        #expect(sample.time == 1)
        #expect(sample.cpu == 10)
        #expect(sample.memoryPercent == 20)
        #expect(sample.speed == 3.5)
        #expect(sample.prompt == 40)
        let gpu = try #require(sample.gpus?.first)
        #expect(gpu.index == 0)
        #expect(gpu.utilization == 50)
        #expect(gpu.memoryPercent == 60)
    }

    @Test func testRowsIncludeCurrentGaugesAndHistoryGaps() {
        let metrics = EngineMetrics(
            gpus: [GpuStat(index: 0, utilization: 50, memoryUsed: 50, memoryTotal: 100)],
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 200, used: 50),
            speed: 12.5,
            promptProgress: 40,
            history: [
                HistorySample(time: 1, cpu: 10, memoryPercent: 20, speed: 5, prompt: 30, gpus: [HistoryGPU(index: 0, utilization: 40, memoryPercent: 50)]),
                HistorySample(time: 2)
            ]
        )
        let rows = MetricChartPresentation.rows(metrics)
        #expect(rows.map { $0.label } == ["CPU", "Memory", "GPU 0", "GPU 0 memory", "Speed", "Prompt"])
        let cpu = rows.first { $0.label == "CPU" }!
        #expect(cpu.current == 25)
        #expect(cpu.currentText == "25%")
        #expect(cpu.samples == [10, nil])
        #expect(cpu.maximum == 100)
        let gpu = rows.first { $0.label == "GPU 0" }!
        #expect(gpu.current == 50)
        #expect(gpu.samples == [40, nil])
        let speed = rows.first { $0.label == "Speed" }!
        #expect(speed.currentText == "12.5 tokens/s")
        #expect(speed.maximum == 12.5)
        let prompt = rows.first { $0.label == "Prompt" }!
        #expect(prompt.samples == [30, nil])
    }

    @Test func testStoppedEngineRetainsHistoryWithoutCurrentValues() {
        let metrics = EngineMetrics(
            state: .stopped,
            history: [HistorySample(time: 1, cpu: 80, memoryPercent: 70)]
        )
        let rows = MetricChartPresentation.rows(metrics)
        let cpu = rows.first { $0.label == "CPU" }!
        #expect(cpu.current == nil)
        #expect(cpu.currentText == nil)
        #expect(cpu.samples == [80])
    }

    @Test func testMissingMetricsAreUnavailableNotZero() {
        let rows = MetricChartPresentation.rows(nil)
        #expect(rows.map { $0.label } == ["CPU", "Memory", "GPU", "Speed", "Prompt"])
        #expect(rows.allSatisfy { $0.current == nil && $0.currentText == nil && $0.samples.isEmpty })
        #expect(MetricChartPresentation.isResourceMetricLine("CPU: 0%"))
        #expect(!MetricChartPresentation.isResourceMetricLine("Requests in flight: 2"))
    }
}
