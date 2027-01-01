import AppKit
import NibmarkCore
import XCTest
@testable import NibmarkEditor

@MainActor
final class HistoryWindowTests: XCTestCase {
    func testActionsOnTheSelectedCapture() throws {
        let suite = "NibmarkHistoryWindowTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let saved = root.appendingPathComponent("saved")
        try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("nibmark-history-test"))
        let history = HistoryStore(directory: root.appendingPathComponent("history"))
        defer {
            history.flush()
            pasteboard.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let now = Date()
        history.record(Capture(image: image, scale: 1, appName: "Older"), limit: .fifty, now: now.addingTimeInterval(-10))
        history.record(Capture(image: image, scale: 1, appName: "Newer"), limit: .fifty, now: now)
        let settings = SettingsStore(defaults: defaults)
        settings.setSaveDirectory(saved)

        var edited: [String?] = []
        let controller = HistoryWindowController(history: history, settings: settings, pasteboard: pasteboard) {
            edited.append($0.appName)
        }
        controller.reload()
        XCTAssertEqual(controller.entries.map(\.appName), ["Newer", "Older"])
        XCTAssertFalse(controller.copyButton.isEnabled)
        XCTAssertTrue(controller.empty.isHidden)

        controller.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        XCTAssertTrue(controller.copyButton.isEnabled)
        controller.copySelected()
        XCTAssertNotNil(pasteboard.data(forType: .png))
        controller.saveSelected()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: saved.path).count, 1)
        controller.editSelected()
        XCTAssertEqual(edited, ["Older"])

        controller.removeSelected()
        XCTAssertEqual(controller.entries.map(\.appName), ["Newer"])

        controller.confirmsClearing = { false }
        controller.clearAll()
        XCTAssertEqual(controller.entries.count, 1)
        controller.confirmsClearing = { true }
        controller.clearAll()
        XCTAssertEqual(controller.entries.count, 0)
        XCTAssertFalse(controller.empty.isHidden)
        XCTAssertFalse(controller.clearButton.isEnabled)
    }
}
