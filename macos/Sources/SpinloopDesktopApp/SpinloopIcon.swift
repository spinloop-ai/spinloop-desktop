import AppKit

public enum SpinloopIcon {
    public static let accessibilityName = "Spinloop Desktop"
    private static let menuBarPointSize: CGFloat = 22
    private static let renderingScale: CGFloat = 4

    /// A monochrome X with a rounded-square opening and four separate orbital
    /// arcs. NSImage's template flag lets AppKit choose the menu-bar colour in
    /// both light and dark appearances; only the alpha mask is significant.
    public static func makeImage() -> NSImage {
        let image = NSImage(size: NSSize(width: menuBarPointSize, height: menuBarPointSize))
        image.isTemplate = true
        image.accessibilityDescription = accessibilityName

        // Keep a high-resolution alpha representation behind the 22-point image
        // so the opening and thin orbital arcs remain legible on Retina displays.
        let pixelSide = Int(menuBarPointSize * renderingScale)
        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSide,
            pixelsHigh: pixelSide,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            assertionFailure("Unable to allocate the Spinloop icon bitmap")
            return image
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
        NSGraphicsContext.current?.cgContext.scaleBy(x: renderingScale, y: renderingScale)

        NSColor.labelColor.setStroke()
        let cross = NSBezierPath()
        cross.lineWidth = 3.2
        cross.lineCapStyle = .round
        cross.move(to: NSPoint(x: 3.5, y: 3.5))
        cross.line(to: NSPoint(x: 18.5, y: 18.5))
        cross.move(to: NSPoint(x: 3.5, y: 18.5))
        cross.line(to: NSPoint(x: 18.5, y: 3.5))
        cross.stroke()

        // Cut the opening out of the cross rather than painting a background,
        // so the centre remains transparent in every appearance.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .clear
        NSColor.clear.setFill()
        let opening = NSBezierPath(
            roundedRect: NSRect(x: 8, y: 8, width: 6, height: 6),
            xRadius: 1.5,
            yRadius: 1.5
        )
        opening.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.labelColor.setStroke()
        strokeOrbit(startAngle: 65, endAngle: 115)   // top
        strokeOrbit(startAngle: -25, endAngle: 25)   // right
        strokeOrbit(startAngle: 245, endAngle: 295)  // bottom
        strokeOrbit(startAngle: 155, endAngle: 205)  // left
        NSGraphicsContext.restoreGraphicsState()

        image.addRepresentation(representation)
        return image
    }

    private static func strokeOrbit(startAngle: CGFloat, endAngle: CGFloat) {
        let arc = NSBezierPath()
        arc.lineWidth = 1.4
        arc.lineCapStyle = .round
        arc.appendArc(
            withCenter: NSPoint(x: 11, y: 11),
            radius: 8.8,
            startAngle: startAngle,
            endAngle: endAngle
        )
        arc.stroke()
    }
}
