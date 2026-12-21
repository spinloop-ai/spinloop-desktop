import AppKit
import Foundation
import XCTest
@testable import SpinloopDesktopApp

final class AppBundleTests: XCTestCase {
    private var resourcesURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SpinloopDesktopApp/Resources")
    }

    func testInfoPlistIsMenuBarOnly() throws {
        let url = resourcesURL.appendingPathComponent("Info.plist")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        XCTAssertEqual(plist["LSUIElement"] as? Bool, true)
        XCTAssertEqual(plist["CFBundlePackageType"] as? String, "APPL")
    }

    func testIconIsTemplateAccessibleAndSized() {
        let image = SpinloopIcon.makeImage()
        XCTAssertTrue(image.isTemplate)
        XCTAssertEqual(image.accessibilityDescription, "Spinloop")
        XCTAssertEqual(image.accessibilityDescription, SpinloopIcon.accessibilityName)
        XCTAssertEqual(image.size.width, 22)
        XCTAssertEqual(image.size.height, 22)
        XCTAssertFalse(image.representations.isEmpty)
    }

    func testMenuBarImageHasCrossOpeningAndFourOrbits() {
        let image = SpinloopIcon.makeImage()
        assertIconGeometry(render(image), side: 88)
    }

    func testIconRendersInLightAndDarkAppearances() {
        let previous = NSAppearance.current
        defer { NSAppearance.current = previous }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance.current = NSAppearance(named: name)!
            let image = SpinloopIcon.makeImage()
            XCTAssertTrue(image.isTemplate)
            assertIconGeometry(render(image), side: 88)
        }
    }

    func testBundledSVGAndICNSHaveTheSameGeometry() throws {
        let svgURL = resourcesURL.appendingPathComponent("SpinloopIcon.svg")
        guard let svgImage = NSImage(contentsOf: svgURL) else {
            XCTFail("Could not load SpinloopIcon.svg")
            return
        }
        assertIconGeometry(render(svgImage), side: 88)

        let svg = try String(contentsOf: svgURL, encoding: .utf8)
        XCTAssertTrue(svg.contains("id=\"central-opening\""))
        XCTAssertTrue(svg.contains("rx=\"69.818\""))
        for identifier in ["orbit-top", "orbit-right", "orbit-bottom", "orbit-left"] {
            XCTAssertTrue(svg.contains("id=\"\(identifier)\""), "Missing \(identifier)")
        }

        let icnsURL = resourcesURL.appendingPathComponent("SpinloopIcon.icns")
        guard let icnsImage = NSImage(contentsOf: icnsURL) else {
            XCTFail("Could not load SpinloopIcon.icns")
            return
        }
        assertIconGeometry(render(icnsImage), side: 88)
    }

    private func render(_ image: NSImage, side: Int = 88) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func assertIconGeometry(_ rep: NSBitmapImageRep, side: Int) {
        let transparentPoints = [
            NSPoint(x: 11, y: 11), // centre of the rounded-square opening
            NSPoint(x: 10, y: 10),
            NSPoint(x: 12, y: 12),
            NSPoint(x: 10, y: 12),
            NSPoint(x: 12, y: 10),
            NSPoint(x: 0.5, y: 0.5), // transparent canvas, not a baked background
            NSPoint(x: 21.5, y: 21.5)
        ]
        for point in transparentPoints {
            XCTAssertTrue(alpha(at: point, in: rep, side: side) < 8, "Expected transparency at \(point)")
        }

        let opaquePoints = [
            NSPoint(x: 5, y: 5), NSPoint(x: 17, y: 5),
            NSPoint(x: 5, y: 17), NSPoint(x: 17, y: 17),
            NSPoint(x: 11, y: 2.2), NSPoint(x: 19.8, y: 11),
            NSPoint(x: 11, y: 19.8), NSPoint(x: 2.2, y: 11),
            // These diagonal points lie outside the rounded corners. A
            // square-cut opening would incorrectly make them transparent.
            NSPoint(x: 8.25, y: 8.25), NSPoint(x: 13.75, y: 13.75),
            NSPoint(x: 8.25, y: 13.75), NSPoint(x: 13.75, y: 8.25)
        ]
        for point in opaquePoints {
            XCTAssertTrue(alpha(at: point, in: rep, side: side) > 100, "Expected an arm or orbit at \(point)")
        }
    }

    private func alpha(at point: NSPoint, in rep: NSBitmapImageRep, side: Int) -> UInt8 {
        let x = min(max(Int(point.x / 22 * CGFloat(side)), 0), side - 1)
        let y = min(max(Int(point.y / 22 * CGFloat(side)), 0), side - 1)
        let offset = y * rep.bytesPerRow + x * rep.samplesPerPixel
        let alphaOffset = rep.bitmapFormat.contains(.alphaFirst) ? 0 : rep.samplesPerPixel - 1
        return rep.bitmapData![offset + alphaOffset]
    }
}
