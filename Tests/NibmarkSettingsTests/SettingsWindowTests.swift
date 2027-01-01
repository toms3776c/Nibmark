import AppKit
import NibmarkCore
import XCTest
@testable import NibmarkSettings

final class KeyMappingTests: XCTestCase {
    func testLabelsAndMenuEquivalents() {
        let letter = KeyMapping.shortcut(keyCode: 0, flags: [.command, .capsLock], characters: "a")
        XCTAssertEqual(letter?.displayString, "⌘A")
        XCTAssertEqual(letter.map(KeyMapping.menuKeyEquivalent), "a")

        let arrow = KeyMapping.shortcut(keyCode: 123, flags: [.option, .function, .numericPad], characters: "\u{F702}")
        XCTAssertEqual(arrow?.displayString, "⌥←")

        let function = KeyMapping.shortcut(keyCode: 122, flags: .function, characters: "\u{F704}")
        XCTAssertEqual(function?.displayString, "F1")
        XCTAssertEqual(function.map(KeyMapping.menuKeyEquivalent), "\u{F704}")
    }
}

@MainActor
final class SettingsWindowTests: XCTestCase {
    private let suite = "NibmarkSettingsWindowTests"
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testRecorderKeys() {
        let recorder = ShortcutRecorder()
        var recorded: [Shortcut?] = []
        recorder.onRecord = { recorded.append($0) }

        recorder.accept(Shortcut(keyCode: 53, modifiers: [], label: "⎋"))
        XCTAssertEqual(recorded.count, 0)
        recorder.accept(Shortcut(keyCode: 51, modifiers: [], label: "⌫"))
        XCTAssertEqual(recorded.count, 1)
        XCTAssertNil(recorded[0])
    }

    func testOpenEditorCheckbox() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = SettingsWindowController(store: store, hotKeys: hotKeys) { _ in }
        XCTAssertEqual(controller.openEditor.state, .off)

        controller.openEditor.performClick(nil)
        XCTAssertTrue(store.opensEditorAfterCapture)
        controller.openEditor.performClick(nil)
        XCTAssertFalse(store.opensEditorAfterCapture)
    }

    func testThumbnailDismissalControls() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = SettingsWindowController(store: store, hotKeys: hotKeys) { _ in }
        XCTAssertEqual(controller.timeouts.titleOfSelectedItem, "30秒")
        XCTAssertEqual(controller.saveDismissed.state, .on)

        controller.timeouts.selectItem(at: 0)
        controller.chooseTimeout()
        XCTAssertEqual(store.thumbnailTimeout, .never)
        controller.saveDismissed.performClick(nil)
        XCTAssertFalse(store.savesDismissedThumbnails)
    }

    func testFileNamePresetsAndTokens() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = SettingsWindowController(store: store, hotKeys: hotKeys) { _ in }
        XCTAssertEqual(controller.presets.indexOfSelectedItem, 0)

        controller.presets.selectItem(at: 2)
        controller.choosePreset()
        XCTAssertEqual(store.fileNameTemplate, "image")
        XCTAssertEqual(controller.template.stringValue, "image")
        XCTAssertTrue(controller.preview.stringValue.contains("image.png"))
        XCTAssertTrue(controller.preview.stringValue.contains("上書き"))

        controller.insertToken(NSButton(title: FileNaming.dateToken, target: nil, action: nil))
        XCTAssertEqual(store.fileNameTemplate, "image{日付}")
        XCTAssertEqual(controller.presets.titleOfSelectedItem, "カスタム")
    }

    func testRejectedShortcutsAreNotStored() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = SettingsWindowController(store: store, hotKeys: hotKeys) { _ in }

        controller.change(.area, to: CaptureMode.window.defaultShortcut)
        XCTAssertEqual(store.shortcut(for: .area)?.displayString, "⌃⇧4")
        XCTAssertTrue(controller.message.stringValue.contains("ウィンドウを撮影"))

        controller.change(.area, to: Shortcut(keyCode: 0, modifiers: [], label: "A"))
        XCTAssertEqual(store.shortcut(for: .area)?.displayString, "⌃⇧4")

        controller.change(.area, to: Shortcut(keyCode: 0, modifiers: [.control, .option], label: "A"))
        XCTAssertEqual(store.shortcut(for: .area)?.displayString, "⌃⌥A")
    }
}
