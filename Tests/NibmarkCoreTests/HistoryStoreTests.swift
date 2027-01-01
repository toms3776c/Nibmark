import XCTest
@testable import NibmarkCore

final class HistoryStoreTests: XCTestCase {
    private var directory: URL!
    private var store: HistoryStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = HistoryStore(directory: directory)
    }

    override func tearDown() {
        store.flush()
        try? FileManager.default.removeItem(at: directory)
    }

    private func capture(width: Int = 4, appName: String? = "Safari") throws -> Capture {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return Capture(image: try XCTUnwrap(context.makeImage()), scale: 2, appName: appName)
    }

    func testRecordedCaptureComesBack() throws {
        let original = try capture()
        store.record(original, limit: .fifty)
        // Another instance, as after a restart. It cannot wait for this one's writing.
        store.flush()
        let entry = try XCTUnwrap(HistoryStore(directory: directory).entries().first)
        XCTAssertEqual(entry.appName, "Safari")
        XCTAssertFalse(entry.isEdited)
        let reopened = try XCTUnwrap(store.capture(for: entry))
        XCTAssertEqual(reopened.image.width, 4)
        XCTAssertEqual(reopened.scale, 2)
        XCTAssertEqual(reopened.date.timeIntervalSince1970, original.date.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertNotNil(store.thumbnail(for: entry, maxPixels: 2))
    }

    func testKeepsTheNewestUpToTheLimit() throws {
        let start = Date()
        for index in 1...22 {
            store.record(try capture(width: index), limit: .twenty, now: start.addingTimeInterval(Double(index)))
        }
        let entries = store.entries(now: start.addingTimeInterval(100))
        XCTAssertEqual(entries.map(\.pixelWidth), Array((3...22).reversed()))
        store.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 40)
    }

    func testOldEntriesGoAway() throws {
        let now = Date()
        store.record(try capture(), limit: .fifty, now: now)
        XCTAssertEqual(store.entries(now: now.addingTimeInterval(HistoryStore.maximumAge - 1)).count, 1)
        XCTAssertEqual(store.entries(now: now.addingTimeInterval(HistoryStore.maximumAge + 1)).count, 0)
        store.prune(limit: .fifty, now: now.addingTimeInterval(HistoryStore.maximumAge + 1))
        store.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    func testSameIdReplacesTheEntry() throws {
        let id = UUID()
        store.record(try capture(width: 4), id: id, isEdited: true, limit: .fifty)
        store.record(try capture(width: 8), id: id, isEdited: true, limit: .fifty)
        XCTAssertEqual(store.entries().map(\.pixelWidth), [8])
    }

    func testOffRecordsNothingAndEmptiesWhatIsThere() throws {
        store.record(try capture(), limit: .off)
        XCTAssertEqual(store.entries(), [])
        store.record(try capture(), limit: .fifty)
        store.prune(limit: .off)
        XCTAssertEqual(store.entries(), [])
    }

    func testRemovingLeavesOtherFilesAlone() throws {
        store.record(try capture(), limit: .fifty)
        store.record(try capture(), limit: .fifty)
        let first = try XCTUnwrap(store.entries().first)
        store.remove([first.id])
        XCTAssertEqual(store.entries().count, 1)
        let other = directory.appendingPathComponent("notes.png")
        try Data("x".utf8).write(to: other)
        store.removeAll()
        XCTAssertEqual(store.entries(), [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["notes.png"])
    }

    func testFilesAreReadableOnlyByTheOwner() throws {
        store.record(try capture(), limit: .fifty)
        let entry = try XCTUnwrap(store.entries().first)
        let file = directory.appendingPathComponent("\(entry.id.uuidString).png")
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
    }
}
