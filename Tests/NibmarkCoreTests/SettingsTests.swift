import XCTest
@testable import NibmarkCore

final class ShortcutTests: XCTestCase {
    func testDefaultsAreControlShiftDigits() {
        XCTAssertEqual(CaptureMode.fullScreen.defaultShortcut.displayString, "⌃⇧3")
        XCTAssertEqual(CaptureMode.area.defaultShortcut.displayString, "⌃⇧4")
        XCTAssertEqual(CaptureMode.window.defaultShortcut.displayString, "⌃⇧5")
        XCTAssertEqual(CaptureMode.text.defaultShortcut.displayString, "⌃⇧6")
        XCTAssertNil(CaptureMode.area.defaultShortcut.rejectionReason)
    }

    func testNeedsAModifierExceptForFunctionKeys() {
        XCTAssertNotNil(Shortcut(keyCode: 0, modifiers: [], label: "A").rejectionReason)
        XCTAssertNotNil(Shortcut(keyCode: 0, modifiers: .shift, label: "A").rejectionReason)
        XCTAssertNil(Shortcut(keyCode: 0, modifiers: .option, label: "A").rejectionReason)
        XCTAssertNil(Shortcut(keyCode: 122, modifiers: [], label: "F1").rejectionReason)
    }

    func testRefusesBasicEditingShortcuts() {
        XCTAssertNotNil(Shortcut(keyCode: 8, modifiers: .command, label: "C").rejectionReason)
        XCTAssertNotNil(Shortcut(keyCode: 6, modifiers: [.command, .shift], label: "Z").rejectionReason)
        XCTAssertNil(Shortcut(keyCode: 8, modifiers: [.command, .shift], label: "C").rejectionReason)
    }
}

final class SettingsStoreTests: XCTestCase {
    private let suite = "NibmarkSettingsStoreTests"
    private var defaults: UserDefaults!
    private var store: SettingsStore!

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        store = SettingsStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testChangedAndRemovedShortcutsAreKept() {
        let shortcut = Shortcut(keyCode: 0, modifiers: [.command, .shift], label: "A")
        store.setShortcut(shortcut, for: .area)
        store.setShortcut(nil, for: .window)

        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.shortcut(for: .area)?.displayString, "⇧⌘A")
        XCTAssertNil(reloaded.shortcut(for: .window))
        XCTAssertEqual(reloaded.shortcuts.count, 3)
    }

    func testConflictIgnoresTheModeItself() {
        let taken = CaptureMode.window.defaultShortcut
        XCTAssertEqual(store.conflict(with: taken, for: .area), .window)
        XCTAssertNil(store.conflict(with: taken, for: .window))
    }

    func testFileNameTemplate() {
        XCTAssertEqual(store.fileNameTemplate, FileNaming.defaultTemplate)
        store.setFileNameTemplate("image")
        XCTAssertEqual(SettingsStore(defaults: defaults).fileNameTemplate, "image")
        store.setFileNameTemplate("  ")
        XCTAssertEqual(store.fileNameTemplate, FileNaming.defaultTemplate)
        store.setFileNameTemplate("image")
        store.reset()
        XCTAssertEqual(store.fileNameTemplate, FileNaming.defaultTemplate)
    }

    func testOpensEditorAfterCaptureIsOffUntilChosen() {
        XCTAssertFalse(store.opensEditorAfterCapture)
        store.setOpensEditorAfterCapture(true)
        XCTAssertTrue(SettingsStore(defaults: defaults).opensEditorAfterCapture)
        store.reset()
        XCTAssertFalse(store.opensEditorAfterCapture)
    }

    func testThumbnailDismissalSettings() {
        XCTAssertEqual(store.thumbnailTimeout, .thirtySeconds)
        XCTAssertTrue(store.savesDismissedThumbnails)
        store.setThumbnailTimeout(.never)
        store.setSavesDismissedThumbnails(false)
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.thumbnailTimeout, .never)
        XCTAssertFalse(reloaded.savesDismissedThumbnails)
        store.reset()
        XCTAssertEqual(store.thumbnailTimeout, .thirtySeconds)
        XCTAssertTrue(store.savesDismissedThumbnails)
    }

    func testCountdownStartsOverWhileHeld() {
        var countdown = ThumbnailCountdown()
        XCTAssertFalse(countdown.advance(by: 9, isHeld: false, timeout: .tenSeconds))
        XCTAssertFalse(countdown.advance(by: 9, isHeld: true, timeout: .tenSeconds))
        XCTAssertFalse(countdown.advance(by: 9, isHeld: false, timeout: .tenSeconds))
        XCTAssertTrue(countdown.advance(by: 1, isHeld: false, timeout: .tenSeconds))
        XCTAssertFalse(countdown.advance(by: 999, isHeld: false, timeout: .never))
    }

    func testSaveDirectoryAndReset() throws {
        XCTAssertNil(store.customSaveDirectory)
        XCTAssertEqual(try store.saveDirectory().lastPathComponent, "Desktop")

        store.setSaveDirectory(URL(fileURLWithPath: "/tmp/shots", isDirectory: true))
        store.setShortcut(nil, for: .area)
        XCTAssertEqual(try store.saveDirectory().path, "/tmp/shots")

        store.reset()
        XCTAssertNil(store.customSaveDirectory)
        XCTAssertEqual(store.shortcut(for: .area)?.displayString, "⌃⇧4")
    }
}
