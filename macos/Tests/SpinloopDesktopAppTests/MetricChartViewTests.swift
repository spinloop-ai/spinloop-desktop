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

    @Test func testChartViewUpdatesRowAndInvalidatesDrawing() {
        let initialRow = MetricChartRow(
            label: "CPU",
            current: 10,
            currentText: "10%",
            samples: [10],
            maximum: 100,
            unit: .percent
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: initialRow)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 54),
            styleMask: [],
            backing: .buffered,
            defer: false
        )
        window.contentView?.addSubview(view)
        view.needsDisplay = false
        let updatedRow = MetricChartRow(
            label: "CPU",
            current: 90,
            currentText: "90%",
            samples: [10, 90],
            maximum: 100,
            unit: .percent
        )

        view.update(with: updatedRow)

        #expect(view.row == updatedRow)
        #expect(view.toolTip == "CPU: 90%")
        #expect(view.accessibilityLabel() == "CPU: 90%")
        #expect(view.needsDisplay)
    }

    @Test func testChartViewPreservesTransparentBackground() throws {
        let row = MetricChartRow(
            label: "CPU",
            current: 50,
            currentText: "50%",
            samples: [],
            maximum: 100,
            unit: .percent
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: row)
        let window = NSWindow(
            contentRect: view.bounds,
            styleMask: [],
            backing: .buffered,
            defer: false
        )
        window.contentView?.addSubview(view)
        let image = NSImage(size: view.bounds.size)

        image.lockFocus()
        view.draw(view.bounds)
        image.unlockFocus()

        let data = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        let corner = try #require(bitmap.colorAt(x: 0, y: 0))
        #expect(corner.alphaComponent == 0)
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
