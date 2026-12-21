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

    func testIconIsTemplateAndAccessible() {
        let image = SpinloopIcon.makeImage()
        XCTAssertTrue(image.isTemplate)
        XCTAssertEqual(image.accessibilityDescription, SpinloopIcon.accessibilityName)
        XCTAssertEqual(image.size.width, 22)
        XCTAssertTrue(FileManager.default.fileExists(atPath: resourcesURL.appendingPathComponent("SpinloopIcon.icns").path))
    }

    func testIconRendersInLightAndDarkAppearances() {
        let previous = NSAppearance.current
        defer { NSAppearance.current = previous }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance.current = NSAppearance(named: name)!
            let image = SpinloopIcon.makeImage()
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 22,
                pixelsHigh: 22,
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
            image.draw(in: NSRect(x: 0, y: 0, width: 22, height: 22))
            NSGraphicsContext.restoreGraphicsState()
            XCTAssertGreaterThan(rep.tiffRepresentation?.count ?? 0, 0)
        }
    }
}
