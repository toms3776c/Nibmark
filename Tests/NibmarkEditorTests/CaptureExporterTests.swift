import AppKit
import NibmarkCore
import XCTest
@testable import NibmarkEditor

@MainActor
final class CaptureExporterTests: XCTestCase {
    func testKeepsDismissedCaptureAsSettingsSay() throws {
        let suite = "NibmarkDismissalTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let capture = Capture(image: try XCTUnwrap(context.makeImage()), scale: 1)
        let settings = SettingsStore(defaults: defaults)
        settings.setSaveDirectory(directory)
        func fileCount() throws -> Int {
            try FileManager.default.contentsOfDirectory(atPath: directory.path).count
        }

        settings.setSavesDismissedThumbnails(false)
        try CaptureExporter.keepBeforeDismissal(capture, settings: settings)
        XCTAssertEqual(try fileCount(), 0)

        settings.setSavesDismissedThumbnails(true)
        try CaptureExporter.keepBeforeDismissal(capture, settings: settings)
        XCTAssertEqual(try fileCount(), 1)

        settings.setSaveDirectory(directory.appendingPathComponent("missing"))
        XCTAssertThrowsError(try CaptureExporter.keepBeforeDismissal(capture, settings: settings))
    }

    func testCopiesTextToPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("nibmark-text-test"))
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(CaptureExporter.copy(text: "一行目\nsecond line", to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "一行目\nsecond line")
    }
}
