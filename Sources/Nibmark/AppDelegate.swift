import AppKit
import NibmarkCore
import NibmarkEditor
import NibmarkSettings

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let history = HistoryStore()
    private lazy var coordinator = CaptureCoordinator(history: history)
    private lazy var historyWindow = HistoryWindowController(history: history) { [weak self] capture in
        self?.coordinator.editFromHistory(capture)
    }
    private let hotKeys = HotKeyCenter()
    private let settings = SettingsStore()
    private var statusItem: NSStatusItem?
    private lazy var settingsWindow = SettingsWindowController(store: settings, hotKeys: hotKeys) { [weak self] failed in
        guard let self else { return }
        self.updateMenu(unavailable: failed)
        self.history.prune(limit: self.settings.historyLimit)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        hotKeys.start { [weak self] mode in
            self?.coordinator.start(mode)
        }
        setUpStatusItem()
        updateMenu(unavailable: hotKeys.register(settings.shortcuts))
        NSApp.mainMenu = EditorMenu.make()
        history.prune(limit: settings.historyLimit)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard settingsWindow.resolveUnsavedChanges() else { return .terminateCancel }
        guard coordinator.hasUnsavedEdits else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "コピーも保存もしていない注釈があります"
        alert.informativeText = "終了すると注釈は失われます。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "終了する")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        history.flush()
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Nibmark")
        statusItem = item
    }

    private func updateMenu(unavailable: [CaptureMode]) {
        let menu = NSMenu()
        for mode in [CaptureMode.area, .window, .fullScreen, .text] {
            let registered = !unavailable.contains(mode)
            let shortcut = registered ? settings.shortcut(for: mode) : nil
            let menuItem = NSMenuItem(
                title: registered ? mode.title : "\(mode.title)(ショートカット登録失敗)",
                action: #selector(captureFromMenu(_:)),
                keyEquivalent: shortcut.map(KeyMapping.menuKeyEquivalent) ?? ""
            )
            menuItem.keyEquivalentModifierMask = shortcut.map { KeyMapping.flags(from: $0.modifiers) } ?? []
            menuItem.target = self
            menuItem.tag = Int(mode.rawValue)
            menu.addItem(menuItem)
        }
        menu.addItem(.separator())
        let historyItem = NSMenuItem(title: "撮影履歴…", action: #selector(openHistory), keyEquivalent: "")
        historyItem.target = self
        menu.addItem(historyItem)
        let settingsItem = NSMenuItem(title: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(NSMenuItem(title: "Nibmark を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    @objc private func openHistory() {
        historyWindow.show()
    }

    @objc private func openSettings() {
        settingsWindow.show()
    }

    @objc private func captureFromMenu(_ sender: NSMenuItem) {
        guard let mode = CaptureMode(rawValue: UInt32(sender.tag)) else { return }
        // Let the menu finish closing so it is not part of the capture.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.coordinator.start(mode)
        }
    }
}
