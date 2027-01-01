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

    func testMostVisibleWindowIgnoresHiddenParts() {
        let region = CGRect(x: 0, y: 0, width: 100, height: 100)
        let small = CGRect(x: 0, y: 0, width: 30, height: 30)
        let large = CGRect(x: 0, y: 0, width: 100, height: 100)
        // The window behind covers more of the region than the one in front.
        XCTAssertEqual(Geometry.mostVisible(in: region, frames: [small, large]), 1)
        // A window completely behind another never wins.
        XCTAssertEqual(Geometry.mostVisible(in: region, frames: [large, large]), 0)
        // Only 20 of the 100 points of width are left uncovered for the second.
        let left = CGRect(x: 0, y: 0, width: 80, height: 100)
        XCTAssertEqual(Geometry.mostVisible(in: region, frames: [left, large]), 0)
        XCTAssertNil(Geometry.mostVisible(in: region, frames: [CGRect(x: 200, y: 0, width: 50, height: 50)]))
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
    private func name(_ template: String, app: String?) -> String {
        FileNaming.baseName(
            template: template,
            date: Date(timeIntervalSince1970: 0),
            appName: app,
            timeZone: TimeZone(identifier: "UTC")!
        )
    }

    func testDefaultTemplate() {
        XCTAssertEqual(name(FileNaming.defaultTemplate, app: "Safari"), "1970-01-01_00-00-00_Safari")
        XCTAssertEqual(name(FileNaming.defaultTemplate, app: "Google Chrome"), "1970-01-01_00-00-00_Google-Chrome")
    }

    func testMissingAppNameLeavesNoSeparator() {
        XCTAssertEqual(name(FileNaming.defaultTemplate, app: nil), "1970-01-01_00-00-00")
        XCTAssertEqual(name("{アプリ名}_{日付}", app: nil), "1970-01-01")
        XCTAssertEqual(name("{日付}-{アプリ名}-{時刻}", app: ""), "1970-01-01-00-00-00")
    }

    func testFixedTextAndUnsafeCharacters() {
        XCTAssertEqual(name("image", app: "Safari"), "image")
        XCTAssertEqual(name("image.PNG", app: nil), "image")
        XCTAssertEqual(name("a/b:c", app: nil), "a-b-c")
        XCTAssertEqual(name("..hidden", app: nil), "hidden")
        XCTAssertEqual(name("{アプリ名}", app: "{日付}"), "{日付}")
        XCTAssertEqual(name("{アプリ名}", app: nil), "1970-01-01_00-00-00")
        XCTAssertLessThanOrEqual(name(String(repeating: "あ", count: 100), app: nil).utf8.count, 200)
    }

    func testOnlyTemplatesWithoutTokensAreFixed() {
        XCTAssertTrue(FileNaming.isFixedName("image"))
        XCTAssertFalse(FileNaming.isFixedName(FileNaming.defaultTemplate))
        XCTAssertFalse(FileNaming.isFixedName("image_{アプリ名}"))
    }

    func testAvailableURLSkipsExistingFiles() {
        let directory = URL(fileURLWithPath: "/tmp/shots")
        let taken: Set<String> = ["a.png", "a-2.png"]
        let url = FileNaming.availableURL(in: directory, baseName: "a") { taken.contains($0.lastPathComponent) }
        XCTAssertEqual(url.lastPathComponent, "a-3.png")
    }
}
