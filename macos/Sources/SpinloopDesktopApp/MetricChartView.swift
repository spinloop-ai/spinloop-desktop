import AppKit
import SpinloopDesktopCore

@MainActor
public final class MetricChartView: NSView, NSSecureCoding {
    nonisolated public static var supportsSecureCoding: Bool { true }

    public private(set) var row: MetricChartRow
    public private(set) var accessibilitySummary = ""

    public init(frame: NSRect, row: MetricChartRow) {
        self.row = row
        super.init(frame: frame)
        configure()
    }

    public required init?(coder: NSCoder) {
        guard let data = coder.decodeObject(of: NSData.self, forKey: "row") as Data?,
              let decodedRow = try? JSONDecoder().decode(MetricChartRow.self, from: data) else {
            return nil
        }
        self.row = decodedRow
        super.init(coder: coder)
        configure()
    }

    public override func encode(with coder: NSCoder) {
        if let data = try? JSONEncoder().encode(row) {
            coder.encode(data, forKey: "row")
        }
        super.encode(with: coder)
    }

    public func update(with row: MetricChartRow) {
        guard self.row != row else { return }
        self.row = row
        updateToolTip()
        needsDisplay = true
    }

    private func configure() {
        autoresizingMask = .width
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityHelp("Metric gauge and history chart")
        updateToolTip()
    }

    private func updateToolTip() {
        accessibilitySummary = makeAccessibilitySummary()
        toolTip = accessibilitySummary
    }

    public override func accessibilityLabel() -> String? {
        accessibilitySummary
    }

    private func makeAccessibilitySummary() -> String {
        var components = ["\(row.label): \(row.currentText ?? MenuPresentation.unavailable)"]
        let values = row.samples.compactMap { $0 }
        if values.isEmpty {
            components.append("history unavailable")
        } else {
            let minimum = values.min()!
            let maximum = values.max()!
            if minimum == maximum {
                components.append("range \(format(minimum))")
            } else {
                components.append("range \(format(minimum))–\(format(maximum))")
            }
            if values.count > 1 {
                let previous = values[values.count - 2]
                let latest = values[values.count - 1]
                if latest > previous {
                    components.append("trend rising")
                } else if latest < previous {
                    components.append("trend falling")
                } else {
                    components.append("trend steady")
                }
            }
        }
        let gapCount = row.samples.count - values.count
        if gapCount > 0 {
            components.append("\(gapCount) missing \(gapCount == 1 ? "sample" : "samples")")
        }
        return components.joined(separator: ". ") + "."
    }

    private func format(_ value: Double) -> String {
        switch row.unit {
        case .percent:
            return String(format: "%.0f%%", value)
        case .tokensPerSecond:
            return String(format: "%.1f tokens/s", value)
        }
    }

    static func gaugeColour(for row: MetricChartRow, value: Double) -> NSColor {
        thresholdColour(for: row, value: value, lowColour: .systemGreen)
    }

    static func sparklineColour(for row: MetricChartRow, value: Double) -> NSColor {
        thresholdColour(for: row, value: value, lowColour: .controlAccentColor)
    }

    private static func thresholdColour(for row: MetricChartRow, value: Double, lowColour: NSColor) -> NSColor {
        guard row.usesUtilisationThresholds, row.maximum > 0, value.isFinite else {
            return .controlAccentColor
        }
        let percentage = value / row.maximum * 100
        if percentage > 90 {
            return .systemRed
        }
        if percentage >= 80 {
            return .systemYellow
        }
        return lowColour
    }

    public override func draw(_ dirtyRect: NSRect) {
        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        row.label.draw(at: NSPoint(x: 8, y: bounds.height - 17), withAttributes: labelAttributes)

        let currentText = row.currentText ?? MenuPresentation.unavailable
        let currentAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let currentSize = currentText.size(withAttributes: currentAttributes)
        currentText.draw(
            at: NSPoint(x: max(8, bounds.width - currentSize.width - 8), y: bounds.height - 17),
            withAttributes: currentAttributes
        )

        let gauge = NSRect(x: 8, y: bounds.height - 28, width: max(0, bounds.width - 16), height: 5)
        NSColor.quaternaryLabelColor.setFill()
        gauge.fill()
        if let current = row.current, row.maximum > 0 {
            let fraction = min(1, max(0, current / row.maximum))
            let fill = NSRect(x: gauge.minX, y: gauge.minY, width: gauge.width * CGFloat(fraction), height: gauge.height)
            Self.gaugeColour(for: row, value: current).setFill()
            fill.fill()
        }

        drawSparkline(in: NSRect(x: 8, y: 7, width: max(0, bounds.width - 16), height: 12))
    }

    /// Number of samples spanning the full sparkline width at the fixed
    /// interval. Histories longer than this draw their most recent samples;
    /// older samples drop off the left edge.
    static let sparklineMaxSamples = 60

    /// Positions for the samples drawn in `rect`: consecutive samples sit at
    /// a fixed interval of `rect.width / (sparklineMaxSamples - 1)` with the
    /// newest sample at the right edge. Only the most recent
    /// `sparklineMaxSamples` samples are placed, so short histories occupy a
    /// proportionally smaller right-anchored part of the width and longer
    /// histories keep their newest window. `index` is the offset within the
    /// drawn samples; adjacent indices connect, so gaps break the line.
    static func sparklinePoints(
        for row: MetricChartRow,
        in rect: NSRect
    ) -> [(index: Int, position: NSPoint, value: Double)] {
        guard rect.width > 0, rect.height > 0 else { return [] }
        let visible = row.samples.suffix(sparklineMaxSamples)
        let step = rect.width / CGFloat(sparklineMaxSamples - 1)
        return visible.enumerated().compactMap { offset, value -> (index: Int, position: NSPoint, value: Double)? in
            guard let value, row.maximum > 0, value.isFinite else { return nil }
            let fraction = min(1, max(0, value / row.maximum))
            let x = rect.maxX - step * CGFloat(visible.count - 1 - offset)
            return (
                offset,
                NSPoint(x: x, y: rect.minY + rect.height * CGFloat(fraction)),
                value
            )
        }
    }

    private func drawSparkline(in rect: NSRect) {
        let points = Self.sparklinePoints(for: row, in: rect)
        guard !points.isEmpty else { return }

        if points.count > 1 {
            let path = NSBezierPath()
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            var previousIndex: Int?
            for point in points {
                if previousIndex == point.index - 1 {
                    path.line(to: point.position)
                } else {
                    path.move(to: point.position)
                }
                previousIndex = point.index
            }
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        }

        // A single path cannot represent different threshold colours at
        // different samples. Keep the connecting geometry neutral and draw
        // each available point with the colour of its own value.
        for point in points {
            Self.sparklineColour(for: row, value: point.value).setFill()
            NSBezierPath(ovalIn: NSRect(
                x: point.position.x - 2,
                y: point.position.y - 2,
                width: 4,
                height: 4
            )).fill()
        }
    }
}
