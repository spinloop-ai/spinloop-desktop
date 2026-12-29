import AppKit

/// Full-colour artwork used by the About window. The bundle icon is stored as
/// SpinloopAppIcon.icns; this programmatic variant keeps the About screen
/// independent of resource-bundle lookup and remains crisp at small sizes.
public enum SpinloopAppIcon {
    public static let accessibilityName = "Spinloop"
    private static let renderingScale: CGFloat = 4

    public static func makeImage(side: CGFloat = 64) -> NSImage {
        makeTile(side: side, flatBackground: false)
    }

    /// A flatter variant of the app icon for the About window's smaller size.
    public static func makeAboutImage(side: CGFloat = 64) -> NSImage {
        makeTile(side: side, flatBackground: true)
    }

    private static func makeTile(side: CGFloat, flatBackground: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side))
        image.accessibilityDescription = accessibilityName
        let pixelSide = max(1, Int(side * renderingScale))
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
            assertionFailure("Unable to allocate the Spinloop app icon bitmap")
            return image
        }

        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: representation)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: renderingScale, y: renderingScale)
        let rect = NSRect(x: 0, y: 0, width: side, height: side)
        let tile = NSBezierPath(
            roundedRect: rect,
            xRadius: side * 0.215,
            yRadius: side * 0.215
        )

        context.cgContext.saveGState()
        tile.addClip()
        if flatBackground {
            NSColor(red: 0.075, green: 0.115, blue: 0.098, alpha: 1).setFill()
            tile.fill()
        } else {
            let gradient = NSGradient(colors: [
                NSColor(red: 0.16, green: 0.22, blue: 0.19, alpha: 1),
                NSColor(red: 0.09, green: 0.14, blue: 0.12, alpha: 1),
                NSColor(red: 0.055, green: 0.085, blue: 0.075, alpha: 1)
            ])!
            gradient.draw(in: rect, angle: 90)
        }
        context.cgContext.restoreGState()

        let markSide = side * 0.76
        let mark = makeMark(
            side: markSide,
            foreground: NSColor(red: 0.97, green: 0.98, blue: 0.975, alpha: 1),
            accent: NSColor(red: 0.208, green: 0.816, blue: 0.729, alpha: 1)
        )
        let inset = (side - markSide) / 2
        mark.draw(
            in: NSRect(x: inset, y: inset, width: markSide, height: markSide),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(representation)
        return image
    }

    private static func makeMark(side: CGFloat, foreground: NSColor, accent: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side))
        let pixelSide = max(1, Int(side * renderingScale))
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
            assertionFailure("Unable to allocate the Spinloop mark bitmap")
            return image
        }

        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: representation)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: renderingScale, y: renderingScale)
        let unit = side / 22
        context.cgContext.scaleBy(x: unit, y: unit)

        foreground.setStroke()
        let cross = NSBezierPath()
        cross.lineWidth = 3.2
        cross.lineCapStyle = .round
        cross.move(to: NSPoint(x: 3.5, y: 3.5))
        cross.line(to: NSPoint(x: 18.5, y: 18.5))
        cross.move(to: NSPoint(x: 3.5, y: 18.5))
        cross.line(to: NSPoint(x: 18.5, y: 3.5))
        cross.stroke()

        accent.setStroke()
        for (startAngle, endAngle) in [
            (65.0, 115.0),
            (-25.0, 25.0),
            (245.0, 295.0),
            (155.0, 205.0)
        ] {
            let orbit = NSBezierPath()
            orbit.lineWidth = 1.4
            orbit.lineCapStyle = .round
            orbit.appendArc(
                withCenter: NSPoint(x: 11, y: 11),
                radius: 8.8,
                startAngle: startAngle,
                endAngle: endAngle
            )
            orbit.stroke()
        }

        // Clear the rounded opening after drawing the cross so the tile shows
        // through it, just as it does in the bundled vector artwork.
        let opening = NSBezierPath(
            roundedRect: NSRect(x: 8, y: 8, width: 6, height: 6),
            xRadius: 1.5,
            yRadius: 1.5
        )
        context.cgContext.saveGState()
        context.cgContext.setBlendMode(.clear)
        opening.fill()
        context.cgContext.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(representation)
        return image
    }
}
