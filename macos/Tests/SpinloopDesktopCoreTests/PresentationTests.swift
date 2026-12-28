import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
struct PresentationTests {
    @Test func testMissingSupplementaryStatisticsAreOmitted() {
        let instance = EngineInstance(instanceId: "one", state: .running)
        #expect(MenuPresentation.identity(instance) == MenuPresentation.unavailable)
        #expect(MenuPresentation.uptime(instance) == MenuPresentation.unavailable)
        #expect(MenuPresentation.metricsLines(nil).isEmpty)
        #expect(MenuPresentation.metricsLines(EngineMetrics()).isEmpty)
    }

    @Test func testAvailableSupplementaryStatisticsAreFormatted() {
        let instance = EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", uptimeSeconds: 65)
        let metrics = EngineMetrics(
            tokens: TokenStats(running: 0, generationTokens: 100),
            gpus: [GpuStat(index: 0, name: "Apple M4", utilization: 90)],
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 8 * 1024 * 1024 * 1024, used: 4 * 1024 * 1024 * 1024),
            speed: 12.5,
            promptProgress: 40,
            promptEtaSeconds: 65
        )

        let lines = MenuPresentation.metricsLines(metrics)

        #expect(MenuPresentation.identity(instance) == "org/model · llamacpp")
        #expect(MenuPresentation.uptime(instance) == "1m 05s")
        #expect(lines == ["ETA: 1m 05s", "Requests in flight: 0", "Generation tokens: 100"])
        #expect(!lines.contains("Apple M4: 90%"))
        #expect(!lines.contains { $0.hasPrefix("CPU:") || $0.hasPrefix("Speed:") })
    }
}
