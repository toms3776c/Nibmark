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
private final class FakeLoginItem: LoginItem {
    struct Refused: Error {}
    var state = LoginItemState.off
    var refuses = false
    private(set) var changes: [Bool] = []

    func setEnabled(_ enabled: Bool) throws {
        changes.append(enabled)
        if refuses { throw Refused() }
        state = enabled ? .on : .off
    }

    func openSystemSettings() {}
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

    private func makeController(
        _ store: SettingsStore,
        _ hotKeys: HotKeyCenter,
        _ loginItem: FakeLoginItem? = nil
    ) -> SettingsWindowController {
        // Never the real one, which would change the login items of this Mac.
        SettingsWindowController(store: store, hotKeys: hotKeys, loginItem: loginItem ?? FakeLoginItem()) { _ in }
    }

    func testLaunchAtLoginIsAppliedOnSave() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let loginItem = FakeLoginItem()
        let controller = makeController(store, hotKeys, loginItem)
        controller.showPage(.general)
        XCTAssertEqual(controller.launchAtLogin.state, .off)
        XCTAssertTrue(controller.approvalNote.isHidden)

        controller.launchAtLogin.performClick(nil)
        XCTAssertEqual(loginItem.changes, [], "not before saving")
        XCTAssertTrue(controller.save())
        XCTAssertEqual(loginItem.changes, [true])
        XCTAssertFalse(controller.saveButton.isEnabled)

        controller.launchAtLogin.performClick(nil)
        XCTAssertTrue(controller.save())
        XCTAssertEqual(loginItem.changes, [true, false])
    }

    func testLaunchAtLoginFailureAndApproval() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let loginItem = FakeLoginItem()
        loginItem.refuses = true
        let controller = makeController(store, hotKeys, loginItem)

        controller.launchAtLogin.performClick(nil)
        XCTAssertFalse(controller.save())
        XCTAssertEqual(controller.launchAtLogin.state, .off)
        XCTAssertTrue(controller.message.stringValue.contains("変更できませんでした"))

        // Switched off in System Settings while the window was in the background.
        loginItem.state = .needsApproval
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        XCTAssertEqual(controller.launchAtLogin.state, .on)
        XCTAssertFalse(controller.approvalNote.isHidden)
        XCTAssertFalse(controller.saveButton.isEnabled)
    }

    func testOpenEditorCheckbox() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = makeController(store, hotKeys)
        controller.showPage(.afterCapture)
        XCTAssertEqual(controller.openEditor.state, .off)
        XCTAssertFalse(controller.saveButton.isEnabled)

        controller.openEditor.performClick(nil)
        XCTAssertFalse(store.opensEditorAfterCapture, "not before saving")
        XCTAssertTrue(controller.saveButton.isEnabled)
        controller.saveButton.performClick(nil)
        XCTAssertTrue(store.opensEditorAfterCapture)
        XCTAssertFalse(controller.saveButton.isEnabled)

        controller.openEditor.performClick(nil)
        controller.openEditor.performClick(nil)
        XCTAssertFalse(controller.saveButton.isEnabled, "back to what is saved")
    }

    func testThumbnailDismissalControls() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = makeController(store, hotKeys)
        controller.showPage(.afterCapture)
        XCTAssertEqual(controller.timeouts.titleOfSelectedItem, "30秒")
        XCTAssertEqual(controller.saveDismissed.state, .on)

        controller.timeouts.selectItem(at: 0)
        controller.chooseTimeout()
        controller.saveDismissed.performClick(nil)
        XCTAssertEqual(store.thumbnailTimeout, .thirtySeconds)
        XCTAssertTrue(store.savesDismissedThumbnails)

        controller.save()
        XCTAssertEqual(store.thumbnailTimeout, .never)
        XCTAssertFalse(store.savesDismissedThumbnails)
    }

    func testHistoryLimitIsAppliedOnSave() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = makeController(store, hotKeys)
        controller.showPage(.saving)
        XCTAssertEqual(controller.historyLimits.titleOfSelectedItem, "50枚")

        controller.historyLimits.selectItem(at: 0)
        controller.chooseHistoryLimit()
        XCTAssertEqual(store.historyLimit, .fifty, "not before saving")
        controller.save()
        XCTAssertEqual(store.historyLimit, .off)
        store.reset()
        XCTAssertEqual(store.historyLimit, .fifty)
    }

    func testFileNamePresetsAndTokens() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = makeController(store, hotKeys)
        controller.showPage(.saving)
        XCTAssertEqual(controller.presets.indexOfSelectedItem, 0)

        controller.presets.selectItem(at: 2)
        controller.choosePreset()
        XCTAssertEqual(controller.draft.fileNameTemplate, "image")
        XCTAssertEqual(controller.template.stringValue, "image")
        XCTAssertTrue(controller.preview.stringValue.contains("image.png"))
        XCTAssertTrue(controller.preview.stringValue.contains("上書き"))

        controller.insertToken(NSButton(title: FileNaming.dateToken, target: nil, action: nil))
        XCTAssertEqual(controller.draft.fileNameTemplate, "image{日付}")
        XCTAssertEqual(controller.presets.titleOfSelectedItem, "カスタム")
        XCTAssertEqual(store.fileNameTemplate, FileNaming.defaultTemplate)

        controller.save()
        XCTAssertEqual(store.fileNameTemplate, "image{日付}")
    }

    func testClosingWithUnsavedChanges() throws {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = makeController(store, hotKeys)
        let window = try XCTUnwrap(controller.window)
        var choice = UnsavedChoice.cancel
        var asked = 0
        controller.askAboutUnsavedChanges = {
            asked += 1
            return choice
        }
        XCTAssertTrue(controller.windowShouldClose(window))
        XCTAssertEqual(asked, 0)

        controller.showPage(.afterCapture)
        controller.openEditor.performClick(nil)
        XCTAssertFalse(controller.windowShouldClose(window))
        XCTAssertTrue(controller.hasUnsavedChanges)

        choice = .discard
        XCTAssertTrue(controller.windowShouldClose(window))
        XCTAssertEqual(controller.openEditor.state, .off)
        XCTAssertFalse(store.opensEditorAfterCapture)

        controller.openEditor.performClick(nil)
        choice = .save
        XCTAssertTrue(controller.windowShouldClose(window))
        XCTAssertTrue(store.opensEditorAfterCapture)
        XCTAssertEqual(asked, 3)
    }

    func testShortcutsAreCheckedAndSavedLater() {
        let store = SettingsStore(defaults: defaults)
        let hotKeys = HotKeyCenter()
        defer { hotKeys.unregisterAll() }
        let controller = makeController(store, hotKeys)

        controller.change(.area, to: CaptureMode.window.defaultShortcut)
        XCTAssertEqual(controller.draft.shortcuts[.area]?.displayString, "⌃⇧4")
        XCTAssertTrue(controller.message.stringValue.contains("ウィンドウを撮影"))

        controller.change(.area, to: Shortcut(keyCode: 0, modifiers: [], label: "A"))
        XCTAssertEqual(controller.draft.shortcuts[.area]?.displayString, "⌃⇧4")

        controller.change(.area, to: Shortcut(keyCode: 0, modifiers: [.control, .option], label: "A"))
        XCTAssertEqual(controller.draft.shortcuts[.area]?.displayString, "⌃⌥A")
        XCTAssertEqual(store.shortcut(for: .area)?.displayString, "⌃⇧4")

        controller.save()
        XCTAssertEqual(store.shortcut(for: .area)?.displayString, "⌃⌥A")
    }
}
