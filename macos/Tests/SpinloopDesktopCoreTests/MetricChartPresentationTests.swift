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

    @Test func testMachineRowsIncludeCurrentGaugesAndHistoryGaps() {
        let metrics = EngineMetrics(
            gpus: [GpuStat(index: 0, utilization: 50, memoryUsed: 50, memoryTotal: 100)],
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 200, used: 50),
            history: [
                HistorySample(time: 1, cpu: 10, memoryPercent: 20, gpus: [HistoryGPU(index: 0, utilization: 40, memoryPercent: 50)]),
                HistorySample(time: 2)
            ]
        )
        let rows = MetricChartPresentation.machineRows([metrics])
        #expect(rows.map { $0.label } == ["CPU", "Memory", "GPU 0", "GPU 0 memory"])
        let cpu = rows.first { $0.label == "CPU" }!
        #expect(cpu.current == 25)
        #expect(cpu.currentText == "25%")
        #expect(cpu.samples == [10, nil])
        #expect(cpu.maximum == 100)
        #expect(cpu.usesUtilisationThresholds)
        let memory = rows.first { $0.label == "Memory" }!
        #expect(memory.usesUtilisationThresholds)
        let gpu = rows.first { $0.label == "GPU 0" }!
        #expect(gpu.current == 50)
        #expect(gpu.samples == [40, nil])
        #expect(gpu.usesUtilisationThresholds)
        let gpuMemory = rows.first { $0.label == "GPU 0 memory" }!
        #expect(gpuMemory.usesUtilisationThresholds)
    }

    @Test func testEngineRowsOnlyIncludeSpeedAndPrompt() {
        let metrics = EngineMetrics(
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 200, used: 50),
            speed: 12.5,
            promptProgress: 40,
            history: [
                HistorySample(time: 1, cpu: 10, speed: 5, prompt: 30),
                HistorySample(time: 2)
            ]
        )
        let rows = MetricChartPresentation.engineRows(metrics)
        #expect(rows.map { $0.label } == ["Speed", "Prompt"])
        let speed = rows.first { $0.label == "Speed" }!
        #expect(speed.current == 12.5)
        #expect(speed.currentText == "12.5 tokens/s")
        #expect(speed.samples == [5, nil])
        #expect(speed.maximum == 12.5)
        #expect(!speed.usesUtilisationThresholds)
        let prompt = rows.first { $0.label == "Prompt" }!
        #expect(prompt.current == 40)
        #expect(prompt.samples == [30, nil])
        #expect(!prompt.usesUtilisationThresholds)
    }

    @Test func testMachineRowsMergeEngineHistoriesByTimestamp() {
        let first = EngineMetrics(
            cpu: CpuStat(utilization: 30),
            history: [
                HistorySample(time: 1, cpu: 10, memoryPercent: 20, speed: 5, prompt: 30),
                HistorySample(time: 2, cpu: 12, memoryPercent: 22)
            ]
        )
        let second = EngineMetrics(
            history: [
                HistorySample(time: 2, cpu: 12, memoryPercent: 22, speed: 90, prompt: 80),
                HistorySample(time: 3, cpu: 14, memoryPercent: 24)
            ]
        )
        let rows = MetricChartPresentation.machineRows([first, second])
        #expect(rows.map { $0.label } == ["CPU", "Memory"])
        let cpu = rows.first { $0.label == "CPU" }!
        // The overlapping timestamp 2 appears once; the union covers 1...3.
        #expect(cpu.samples == [10, 12, 14])
        #expect(cpu.current == 30)
        let memory = rows.first { $0.label == "Memory" }!
        #expect(memory.samples == [20, 22, 24])
    }

    @Test func testMachineRowsTakeFirstNonNilHostFieldPerTimestamp() {
        let first = EngineMetrics(history: [HistorySample(time: 1, cpu: 10)])
        let second = EngineMetrics(history: [HistorySample(time: 1, memoryPercent: 40)])
        let rows = MetricChartPresentation.machineRows([first, second])
        #expect(rows.map { $0.label } == ["CPU", "Memory"])
        #expect(rows.first { $0.label == "CPU" }?.samples == [10])
        #expect(rows.first { $0.label == "Memory" }?.samples == [40])
    }

    @Test func testMachineRowsUseFirstReporterCurrentValues() {
        let withoutHost = EngineMetrics(history: [HistorySample(time: 1, cpu: 10)])
        let withHost = EngineMetrics(
            gpus: [GpuStat(index: 1, utilization: 50, memoryUsed: 50, memoryTotal: 100)],
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 200, used: 50)
        )
        let rows = MetricChartPresentation.machineRows([withoutHost, withHost])
        #expect(rows.map { $0.label } == ["CPU", "Memory", "GPU 1", "GPU 1 memory"])
        #expect(rows.first { $0.label == "CPU" }?.current == 25)
        #expect(rows.first { $0.label == "Memory" }?.current == 25)
        #expect(rows.first { $0.label == "GPU 1" }?.current == 50)
    }

    @Test func testMachineRowsUnionGPUIndexesAcrossEngines() {
        let first = EngineMetrics(
            gpus: [GpuStat(index: 0, utilization: 50)],
            history: [HistorySample(time: 1, gpus: [HistoryGPU(index: 0, utilization: 40)])]
        )
        let second = EngineMetrics(history: [HistorySample(time: 2, gpus: [HistoryGPU(index: 1, utilization: 60)])])
        let rows = MetricChartPresentation.machineRows([first, second])
        #expect(rows.map { $0.label } == ["GPU 0", "GPU 1"])
        #expect(rows.first { $0.label == "GPU 0" }?.samples == [40, nil])
        #expect(rows.first { $0.label == "GPU 1" }?.samples == [nil, 60])
    }

    @Test func testStoppedEngineRetainsHistoryWithoutCurrentValues() {
        let metrics = EngineMetrics(
            state: .stopped,
            history: [HistorySample(time: 1, cpu: 80, memoryPercent: 70)]
        )
        let rows = MetricChartPresentation.machineRows([metrics])
        #expect(rows.map { $0.label } == ["CPU", "Memory"])
        let cpu = rows.first { $0.label == "CPU" }!
        #expect(cpu.current == nil)
        #expect(cpu.currentText == nil)
        #expect(cpu.samples == [80])
    }

    @Test func testPartiallyMissingRowsRetainGapsAndActualZero() throws {
        let metrics = EngineMetrics(
            promptProgress: 0,
            history: [
                HistorySample(time: 1),
                HistorySample(time: 2, cpu: 20, prompt: 50)
            ]
        )

        let machineRows = MetricChartPresentation.machineRows([metrics])
        #expect(machineRows.map { $0.label } == ["CPU"])
        let cpu = try #require(machineRows.first { $0.label == "CPU" })
        #expect(cpu.current == nil)
        #expect(cpu.samples == [nil, 20])

        let engineRows = MetricChartPresentation.engineRows(metrics)
        #expect(engineRows.map { $0.label } == ["Prompt"])
        let prompt = try #require(engineRows.first { $0.label == "Prompt" })
        #expect(prompt.current == 0)
        #expect(prompt.samples == [nil, 50])
    }

    @Test func testMissingMetricsOmitUnavailableRows() {
        let emptyList = MetricChartPresentation.machineRows([])
        let allNil = MetricChartPresentation.machineRows([nil, nil])
        let emptyHistory = MetricChartPresentation.machineRows([EngineMetrics(history: [HistorySample(time: 1)])])
        #expect(emptyList.isEmpty)
        #expect(allNil.isEmpty)
        #expect(emptyHistory.isEmpty)
        #expect(MetricChartPresentation.engineRows(nil).isEmpty)
        #expect(MetricChartPresentation.engineRows(EngineMetrics(history: [HistorySample(time: 1)])).isEmpty)
    }
}