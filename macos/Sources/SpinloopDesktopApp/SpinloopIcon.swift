import AppKit

public enum SpinloopIcon {
    public static let accessibilityName = "Spinloop"

    /// A small monochrome loop/S mark. NSImage's template flag lets AppKit
    /// choose the correct menu-bar colour in both light and dark appearances.
    public static func makeImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22))
        image.isTemplate = true
        image.accessibilityDescription = accessibilityName
        image.lockFocus()
        defer { image.unlockFocus() }

        NSColor.labelColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 2.4
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: NSPoint(x: 16, y: 17))
        path.curve(to: NSPoint(x: 6, y: 17), controlPoint1: NSPoint(x: 13, y: 21), controlPoint2: NSPoint(x: 7, y: 21))
        path.curve(to: NSPoint(x: 6, y: 11), controlPoint1: NSPoint(x: 5, y: 13), controlPoint2: NSPoint(x: 17, y: 15))
        path.curve(to: NSPoint(x: 16, y: 5), controlPoint1: NSPoint(x: 5, y: 7), controlPoint2: NSPoint(x: 17, y: 3))
        path.stroke()
        return image
    }
}
