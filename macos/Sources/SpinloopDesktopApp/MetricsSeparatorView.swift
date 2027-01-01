import AppKit

/// A one-point content separator using the system's semantic separator color.
final class MetricsSeparatorView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }
}
