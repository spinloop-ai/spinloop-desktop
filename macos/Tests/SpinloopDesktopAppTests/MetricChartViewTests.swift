import AppKit
import Testing
@testable import SpinloopDesktopApp
@testable import SpinloopDesktopCore

@MainActor
struct MetricChartViewTests {
    @Test func testChartViewExposesRowAndAccessibilityText() {
        let row = MetricChartRow(
            label: "CPU",
            current: 50,
            currentText: "50%",
            samples: [10, nil, 90],
            maximum: 100,
            unit: .percent
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: row)
        #expect(view.row == row)
        #expect(view.toolTip?.contains("CPU: 50%") == true)
        #expect(view.accessibilityLabel()?.contains("CPU: 50%") == true)
        #expect(view.autoresizingMask.contains(.width))
    }

    @Test func testChartViewArchivesAndRestoresItsRow() throws {
        let row = MetricChartRow(
            label: "CPU",
            current: 50,
            currentText: "50%",
            samples: [10, nil, 90],
            maximum: 100,
            unit: .percent
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: row)
        let data = try NSKeyedArchiver.archivedData(withRootObject: view, requiringSecureCoding: false)
        let restored = try NSKeyedUnarchiver.unarchivedObject(ofClass: MetricChartView.self, from: data)
        #expect(restored?.row == row)
    }

    @Test func testUnavailableChartTextDoesNotBecomeZero() {
        let row = MetricChartRow(
            label: "CPU",
            current: nil,
            currentText: nil,
            samples: [nil],
            maximum: 100,
            unit: .percent
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: row)
        #expect(view.toolTip?.contains("Unavailable") == true)
        #expect(view.toolTip?.contains("0%") != true)
    }
}
