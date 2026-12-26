import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
struct PresentationTests {
    @Test func testMissingStatisticsAreUnavailableNotZero() {
        let instance = EngineInstance(instanceId: "one", state: .running)
        #expect(MenuPresentation.identity(instance) == MenuPresentation.unavailable)
        #expect(MenuPresentation.uptime(instance) == MenuPresentation.unavailable)
        let lines = MenuPresentation.metricsLines(nil)
        #expect(lines.contains("Metrics: Unavailable"))
        let emptyMetrics = EngineMetrics()
        let metricLines = MenuPresentation.metricsLines(emptyMetrics)
        #expect(metricLines.contains("Speed: Unavailable"))
        #expect(metricLines.contains("CPU: Unavailable"))
        #expect(!metricLines.contains("Speed: 0.0 tokens/s"))
    }

    @Test func testAvailableStatisticsAreFormatted() {
        let instance = EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", uptimeSeconds: 65)
        let metrics = EngineMetrics(
            tokens: TokenStats(running: 2, generationTokens: 100),
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 8 * 1024 * 1024 * 1024, used: 4 * 1024 * 1024 * 1024),
            speed: 12.5,
            promptProgress: 40
        )
        #expect(MenuPresentation.identity(instance) == "org/model · llamacpp")
        #expect(MenuPresentation.uptime(instance) == "1m 05s")
        #expect(MenuPresentation.metricsLines(metrics).contains("Speed: 12.5 tokens/s"))
        #expect(MenuPresentation.metricsLines(metrics).contains("CPU: 25%"))
    }
}
