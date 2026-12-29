import AppKit
import Foundation
import Testing
@testable import SpinloopDesktopApp

@Suite(.serialized)
@MainActor
struct AppBundleTests {
    private var resourcesURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SpinloopDesktopApp/Resources")
    }

    @Test func testInfoPlistIsMenuBarOnly() throws {
        let url = resourcesURL.appendingPathComponent("Info.plist")
        let data = try Data(contentsOf: url)
        let propertyList = try PropertyListSerialization.propertyList(from: data, format: nil)
        let plist = try #require(propertyList as? [String: Any])
        #expect(plist["LSUIElement"] as? Bool == true)
        #expect(plist["CFBundlePackageType"] as? String == "APPL")
        #expect(plist["CFBundleShortVersionString"] as? String == "dev")
        #expect(plist["CFBundleIconFile"] as? String == "SpinloopAppIcon")
    }

    @Test func testIconIsTemplateAccessibleAndSized() {
        let image = SpinloopIcon.makeImage()
        #expect(image.isTemplate)
        #expect(image.accessibilityDescription == "Spinloop Desktop")
        #expect(image.accessibilityDescription == SpinloopIcon.accessibilityName)
        #expect(image.size.width == 22)
        #expect(image.size.height == 22)
        #expect(!image.representations.isEmpty)
    }

    @Test func testMenuBarImageHasCrossOpeningAndFourOrbits() {
        let image = SpinloopIcon.makeImage()
        assertIconGeometry(render(image), side: 88)
    }

    @Test func testIconRendersInLightAndDarkAppearances() {
        let previous = NSAppearance.current
        defer { NSAppearance.current = previous }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance.current = NSAppearance(named: name)!
            let image = SpinloopIcon.makeImage()
            #expect(image.isTemplate)
            assertIconGeometry(render(image), side: 88)
        }
    }

    @Test func testAppIconAssetsUseARoundedColourTile() throws {
        for name in ["SpinloopAppIcon.svg", "SpinloopAppIcon.icns"] {
            let url = resourcesURL.appendingPathComponent(name)
            let image = try #require(NSImage(contentsOf: url), "Could not load \(name)")
            let rep = render(image, side: 128)
            #expect(alpha(at: NSPoint(x: 0.5, y: 0.5), in: rep, side: 128) < 8)
            #expect(alpha(at: NSPoint(x: 11, y: 11), in: rep, side: 128) > 100)
            #expect(alpha(at: NSPoint(x: 6.5, y: 6.5), in: rep, side: 128) > 100)
            let arc = rgb(at: NSPoint(x: 11, y: 4.4), in: rep, side: 128)
            #expect(Int(arc.green) > Int(arc.red) + 40)
            #expect(Int(arc.blue) > Int(arc.red) + 40)
        }

        let svg = try String(
            contentsOf: resourcesURL.appendingPathComponent("SpinloopAppIcon.svg"),
            encoding: .utf8
        )
        #expect(svg.contains("id=\"tile-clip\""))
        #expect(svg.contains("#35D0BA"))
    }

    @Test func testAboutIconVariantIsAccessibleAndHasTileGeometry() {
        let image = SpinloopAppIcon.makeAboutImage(side: 64)
        #expect(image.size.width == 64)
        #expect(image.size.height == 64)
        #expect(image.accessibilityDescription == SpinloopAppIcon.accessibilityName)
        #expect(!image.representations.isEmpty)

        let rep = render(image, side: 128)
        #expect(alpha(at: NSPoint(x: 0.5, y: 0.5), in: rep, side: 128) < 8)
        #expect(alpha(at: NSPoint(x: 11, y: 11), in: rep, side: 128) > 100)
        #expect(alpha(at: NSPoint(x: 6.5, y: 6.5), in: rep, side: 128) > 100)
        let arc = rgb(at: NSPoint(x: 11, y: 4.4), in: rep, side: 128)
        #expect(Int(arc.green) > Int(arc.red) + 40)
        #expect(Int(arc.blue) > Int(arc.red) + 40)
    }

    @Test func testBundledSVGAndICNSHaveTheSameGeometry() throws {
        let svgURL = resourcesURL.appendingPathComponent("SpinloopIcon.svg")
        let svgImage = try #require(NSImage(contentsOf: svgURL), "Could not load SpinloopIcon.svg")
        assertIconGeometry(render(svgImage), side: 88)

        let svg = try String(contentsOf: svgURL, encoding: .utf8)
        #expect(svg.contains("id=\"central-opening\""))
        #expect(svg.contains("rx=\"69.818\""))
        for identifier in ["orbit-top", "orbit-right", "orbit-bottom", "orbit-left"] {
            #expect(svg.contains("id=\"\(identifier)\""), "Missing \(identifier)")
        }

        let icnsURL = resourcesURL.appendingPathComponent("SpinloopIcon.icns")
        let icnsImage = try #require(NSImage(contentsOf: icnsURL), "Could not load SpinloopIcon.icns")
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
            #expect(alpha(at: point, in: rep, side: side) < 8, "Expected transparency at \(point)")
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
            #expect(alpha(at: point, in: rep, side: side) > 100, "Expected an arm or orbit at \(point)")
        }
    }

    private func alpha(at point: NSPoint, in rep: NSBitmapImageRep, side: Int) -> UInt8 {
        let x = min(max(Int(point.x / 22 * CGFloat(side)), 0), side - 1)
        let y = min(max(Int(point.y / 22 * CGFloat(side)), 0), side - 1)
        let offset = y * rep.bytesPerRow + x * rep.samplesPerPixel
        let alphaOffset = rep.bitmapFormat.contains(.alphaFirst) ? 0 : rep.samplesPerPixel - 1
        return rep.bitmapData![offset + alphaOffset]
    }

    private func rgb(at point: NSPoint, in rep: NSBitmapImageRep, side: Int) -> (red: UInt8, green: UInt8, blue: UInt8) {
        let x = min(max(Int(point.x / 22 * CGFloat(side)), 0), side - 1)
        let y = min(max(Int(point.y / 22 * CGFloat(side)), 0), side - 1)
        let offset = y * rep.bytesPerRow + x * rep.samplesPerPixel
        let redOffset = rep.bitmapFormat.contains(.alphaFirst) ? 1 : 0
        return (
            rep.bitmapData![offset + redOffset],
            rep.bitmapData![offset + redOffset + 1],
            rep.bitmapData![offset + redOffset + 2]
        )
    }
}
