import AppKit
import SpinloopDesktopCore

@MainActor
public final class MetricChartView: NSView, NSSecureCoding {
    nonisolated public static var supportsSecureCoding: Bool { true }

    public private(set) var row: MetricChartRow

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
        updateToolTip()
    }

    private func updateToolTip() {
        toolTip = "\(row.label): \(row.currentText ?? MenuPresentation.unavailable)"
    }

    public override func accessibilityLabel() -> String? {
        "\(row.label): \(row.currentText ?? MenuPresentation.unavailable)"
    }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        bounds.fill()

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
            NSColor.controlAccentColor.setFill()
            fill.fill()
        }

        drawSparkline(in: NSRect(x: 8, y: 7, width: max(0, bounds.width - 16), height: 12))
    }

    private func drawSparkline(in rect: NSRect) {
        let values = row.samples
        guard !values.isEmpty, rect.width > 0, rect.height > 0 else { return }
        NSColor.controlAccentColor.setStroke()
        NSColor.controlAccentColor.setFill()

        if values.count == 1 {
            guard let value = values[0], row.maximum > 0 else { return }
            let fraction = min(1, max(0, value / row.maximum))
            let point = NSPoint(x: rect.midX, y: rect.minY + rect.height * CGFloat(fraction))
            NSBezierPath(ovalIn: NSRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)).fill()
            return
        }

        let path = NSBezierPath()
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        var previousIndex: Int?
        for (index, value) in values.enumerated() {
            guard let value, row.maximum > 0 else {
                previousIndex = nil
                continue
            }
            let fraction = min(1, max(0, value / row.maximum))
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1)
            let point = NSPoint(x: x, y: rect.minY + rect.height * CGFloat(fraction))
            if previousIndex == index - 1 {
                path.line(to: point)
            } else {
                path.move(to: point)
            }
            previousIndex = index
        }
        path.stroke()
    }
}
