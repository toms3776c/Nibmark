import AppKit

/// A menu-bar-only app shows no main menu, but AppKit still needs one to route
/// the editor's keyboard shortcuts.
@MainActor
public enum EditorMenu {
    public static func make() -> NSMenu {
        let main = NSMenu()
        // AppKit treats the first submenu as the application menu.
        main.addItem(submenu("Nibmark", items: []))
        main.addItem(submenu("ファイル", items: [
            item("保存", #selector(EditorCanvasView.saveImage(_:)), "s"),
            item("閉じる", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        let redo = item("やり直す", #selector(EditorCanvasView.redo(_:)), "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        main.addItem(submenu("編集", items: [
            item("取り消す", #selector(EditorCanvasView.undo(_:)), "z"),
            redo,
            .separator(),
            item("カット", #selector(NSText.cut(_:)), "x"),
            item("コピー", #selector(NSText.copy(_:)), "c"),
            item("ペースト", #selector(NSText.paste(_:)), "v"),
            item("すべてを選択", #selector(NSText.selectAll(_:)), "a"),
        ]))
        return main
    }

    private static func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: key)
    }

    private static func submenu(_ title: String, items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }
}
