import CoreGraphics
import XCTest
@testable import NibmarkCore

final class GeometryTests: XCTestCase {
    func testRectIsIndependentOfDragDirection() {
        let expected = CGRect(x: 10, y: 20, width: 30, height: 40)
        XCTAssertEqual(Geometry.rect(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 40, y: 60)), expected)
        XCTAssertEqual(Geometry.rect(from: CGPoint(x: 40, y: 60), to: CGPoint(x: 10, y: 20)), expected)
    }

    func testCropRectFlipsAndScalesForRetina() {
        let crop = Geometry.pixelCropRect(
            selection: CGRect(x: 10, y: 20, width: 100, height: 50),
            viewSize: CGSize(width: 800, height: 600),
            imageSize: CGSize(width: 1600, height: 1200)
        )
        XCTAssertEqual(crop, CGRect(x: 20, y: 1060, width: 200, height: 100))
    }

    func testCropRectIsClippedToImage() {
        let crop = Geometry.pixelCropRect(
            selection: CGRect(x: -50, y: -50, width: 100, height: 100),
            viewSize: CGSize(width: 100, height: 100),
            imageSize: CGSize(width: 100, height: 100)
        )
        XCTAssertEqual(crop, CGRect(x: 0, y: 50, width: 50, height: 50))
    }

    func testAppKitRectOnPrimaryAndUpperScreens() {
        XCTAssertEqual(
            Geometry.appKitRect(fromCoreGraphics: CGRect(x: 0, y: 0, width: 10, height: 20), primaryHeight: 900),
            CGRect(x: 0, y: 880, width: 10, height: 20)
        )
        XCTAssertEqual(
            Geometry.appKitRect(fromCoreGraphics: CGRect(x: 0, y: -100, width: 10, height: 20), primaryHeight: 900),
            CGRect(x: 0, y: 980, width: 10, height: 20)
        )
    }
}

final class FileNamingTests: XCTestCase {
    func testBaseName() {
        let name = FileNaming.baseName(for: Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(name, "Nibmark 1970-01-01 00.00.00")
    }

    func testAvailableURLSkipsExistingFiles() {
        let directory = URL(fileURLWithPath: "/tmp/shots")
        let taken: Set<String> = ["a.png", "a (2).png"]
        let url = FileNaming.availableURL(in: directory, baseName: "a") { taken.contains($0.lastPathComponent) }
        XCTAssertEqual(url.lastPathComponent, "a (3).png")
    }
}
