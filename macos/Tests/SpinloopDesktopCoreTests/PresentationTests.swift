import Foundation
import XCTest
@testable import SpinloopDesktopCore

final class PresentationTests: XCTestCase {
    func testMissingStatisticsAreUnavailableNotZero() {
        let instance = EngineInstance(instanceId: "one", state: .running)
        XCTAssertEqual(MenuPresentation.identity(instance), MenuPresentation.unavailable)
        XCTAssertEqual(MenuPresentation.uptime(instance), MenuPresentation.unavailable)
        let lines = MenuPresentation.metricsLines(nil)
        XCTAssertTrue(lines.contains("Metrics: Unavailable"))
        let emptyMetrics = EngineMetrics()
        let metricLines = MenuPresentation.metricsLines(emptyMetrics)
        XCTAssertTrue(metricLines.contains("Speed: Unavailable"))
        XCTAssertTrue(metricLines.contains("CPU: Unavailable"))
        XCTAssertFalse(metricLines.contains("Speed: 0.0 tokens/s"))
    }

    func testAvailableStatisticsAreFormatted() {
        let instance = EngineInstance(instanceId: "one", state: .running, runner: "llamacpp", model: "org/model", uptimeSeconds: 65)
        let metrics = EngineMetrics(
            speed: 12.5,
            promptProgress: 40,
            cpu: CpuStat(utilization: 25),
            memory: MemoryStat(total: 8 * 1024 * 1024 * 1024, used: 4 * 1024 * 1024 * 1024),
            tokens: TokenStats(running: 2, generationTokens: 100)
        )
        XCTAssertEqual(MenuPresentation.identity(instance), "org/model · llamacpp")
        XCTAssertEqual(MenuPresentation.uptime(instance), "1m 05s")
        XCTAssertTrue(MenuPresentation.metricsLines(metrics).contains("Speed: 12.5 tokens/s"))
        XCTAssertTrue(MenuPresentation.metricsLines(metrics).contains("CPU: 25%"))
    }
}
