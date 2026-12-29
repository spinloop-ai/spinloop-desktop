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
        #expect(view.accessibilitySummary.contains("range 10%–90%"))
        #expect(view.accessibilitySummary.contains("trend rising"))
        #expect(view.accessibilitySummary.contains("1 missing sample"))
        #expect(view.accessibilityRole() == .image)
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
        #expect(view.toolTip?.contains("CPU: 90%") == true)
        #expect(view.accessibilityLabel()?.contains("CPU: 90%") == true)
        #expect(view.accessibilitySummary.contains("range 10%–90%"))
        #expect(view.accessibilitySummary.contains("trend rising"))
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

    @Test func testSpeedChartAccessibilitySummaryUsesUnits() {
        let row = MetricChartRow(
            label: "Speed",
            current: 5,
            currentText: "5.0 tokens/s",
            samples: [1, 3, 2],
            maximum: 5,
            unit: .tokensPerSecond
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: row)
        #expect(view.accessibilitySummary.contains("Speed: 5.0 tokens/s"))
        #expect(view.accessibilitySummary.contains("range 1.0 tokens/s–3.0 tokens/s"))
        #expect(view.accessibilitySummary.contains("trend falling"))
    }

    @Test func testChartTrendUsesLatestValidSamplesAndReportsTrailingGaps() {
        let row = MetricChartRow(
            label: "CPU",
            current: 20,
            currentText: "20%",
            samples: [10, 30, 20, nil],
            maximum: 100,
            unit: .percent
        )
        let view = MetricChartView(frame: NSRect(x: 0, y: 0, width: 360, height: 54), row: row)
        #expect(view.accessibilitySummary.contains("range 10%–30%"))
        #expect(view.accessibilitySummary.contains("trend falling"))
        #expect(view.accessibilitySummary.contains("1 missing sample"))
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
        #expect(view.accessibilitySummary.contains("history unavailable"))
        #expect(view.accessibilitySummary.contains("1 missing sample"))
        #expect(view.accessibilitySummary.contains("0%") == false)
    }

    @Test func testGaugeColoursMatchSpinloopThresholds() {
        let row = makeRow()

        #expect(MetricChartView.gaugeColour(for: row, value: 79.9) == .systemGreen)
        #expect(MetricChartView.gaugeColour(for: row, value: 80) == .systemYellow)
        #expect(MetricChartView.gaugeColour(for: row, value: 90) == .systemYellow)
        #expect(MetricChartView.gaugeColour(for: row, value: 90.1) == .systemRed)
    }

    @Test func testSparklineColoursUseEachSamplesOwnValue() {
        let row = MetricChartRow(
            label: "CPU",
            current: 95,
            currentText: "95%",
            samples: [50, 85, 95],
            maximum: 100,
            unit: .percent
        )

        #expect(MetricChartView.sparklineColour(for: row, value: 50) == .controlAccentColor)
        #expect(MetricChartView.sparklineColour(for: row, value: 80) == .systemYellow)
        #expect(MetricChartView.sparklineColour(for: row, value: 90) == .systemYellow)
        #expect(MetricChartView.sparklineColour(for: row, value: 95) == .systemRed)
    }

    @Test func testNonUtilisationAndInvalidRowsStayNeutral() {
        let speed = makeRow(label: "Speed", unit: .tokensPerSecond, maximum: 10)
        let prompt = makeRow(label: "Prompt")
        let invalidScale = makeRow(maximum: 0)

        for row in [speed, prompt, invalidScale] {
            #expect(MetricChartView.gaugeColour(for: row, value: 100) == .controlAccentColor)
            #expect(MetricChartView.sparklineColour(for: row, value: 100) == .controlAccentColor)
        }
    }

    @Test func testDrawAppliesThresholdColoursToGaugeAndSparklinePoints() throws {
        let row = MetricChartRow(
            label: "CPU",
            current: 95,
            currentText: "95%",
            samples: [50, 85, 95],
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
        // lockFocus renders at the display's backing scale (2x on Retina), so
        // sample coordinates must scale with the bitmap. The image context is
        // also vertically flipped relative to the view, which the sample
        // coordinates already account for.
        let scaleX = bitmap.pixelsWide / Int(view.bounds.width)
        let scaleY = bitmap.pixelsHigh / Int(view.bounds.height)
        let gauge = try #require(bitmap.colorAt(x: 20 * scaleX, y: 26 * scaleY))
        let yellowPoint = try #require(bitmap.colorAt(x: 180 * scaleX, y: 37 * scaleY))
        let redPoint = try #require(bitmap.colorAt(x: 352 * scaleX, y: 36 * scaleY))
        #expect(isRed(gauge))
        #expect(isYellow(yellowPoint))
        #expect(isRed(redPoint))
    }

    private func isRed(_ color: NSColor) -> Bool {
        let rgb = color.usingColorSpace(.deviceRGB) ?? color
        return rgb.redComponent > 0.8 &&
            rgb.redComponent > rgb.greenComponent * 1.5 &&
            rgb.redComponent > rgb.blueComponent * 1.5
    }

    private func isYellow(_ color: NSColor) -> Bool {
        let rgb = color.usingColorSpace(.deviceRGB) ?? color
        // Wide-gamut displays can render systemYellow with a blue component
        // around 0.35 after conversion, so compare blue relative to the
        // red/green channels instead of an absolute cutoff.
        return rgb.redComponent > 0.8 && rgb.greenComponent > 0.5 &&
            rgb.blueComponent < min(rgb.redComponent, rgb.greenComponent) * 0.5
    }

    private func makeRow(
        label: String = "CPU",
        unit: MetricChartUnit = .percent,
        maximum: Double = 100
    ) -> MetricChartRow {
        MetricChartRow(
            label: label,
            current: nil,
            currentText: nil,
            samples: [],
            maximum: maximum,
            unit: unit
        )
    }
}
