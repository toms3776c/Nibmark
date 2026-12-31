import AppKit
import XCTest
@testable import NibmarkEditor

@MainActor
final class CaptureExporterTests: XCTestCase {
    func testCopiesTextToPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("nibmark-text-test"))
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(CaptureExporter.copy(text: "一行目\nsecond line", to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "一行目\nsecond line")
    }
}
