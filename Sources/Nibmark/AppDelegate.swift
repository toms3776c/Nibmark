import AppKit
import NibmarkEditor

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = CaptureCoordinator()
    private let hotKeys = HotKeyCenter()
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let failed = hotKeys.register { [weak self] mode in
            self?.coordinator.start(mode)
        }
        setUpStatusItem(unavailable: failed)
        NSApp.mainMenu = EditorMenu.make()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard coordinator.hasUnsavedEdits else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "コピーも保存もしていない注釈があります"
        alert.informativeText = "終了すると注釈は失われます。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "終了する")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    private func setUpStatusItem(unavailable: [CaptureMode]) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Nibmark")

        let menu = NSMenu()
        for mode in [CaptureMode.area, .window, .fullScreen, .text] {
            let registered = !unavailable.contains(mode)
            let menuItem = NSMenuItem(
                title: registered ? mode.title : "\(mode.title)(ショートカット登録失敗)",
                action: #selector(captureFromMenu(_:)),
                keyEquivalent: registered ? mode.keyEquivalent : ""
            )
            menuItem.keyEquivalentModifierMask = [.control, .shift]
            menuItem.target = self
            menuItem.tag = Int(mode.rawValue)
            menu.addItem(menuItem)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Nibmark を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func captureFromMenu(_ sender: NSMenuItem) {
        guard let mode = CaptureMode(rawValue: UInt32(sender.tag)) else { return }
        // Let the menu finish closing so it is not part of the capture.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.coordinator.start(mode)
        }
    }
}
