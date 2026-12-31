public enum CaptureMode: UInt32, CaseIterable, Sendable {
    case area = 1
    case window = 2
    case fullScreen = 3
    case text = 4

    public var title: String {
        switch self {
        case .area: return "範囲を撮影"
        case .window: return "ウィンドウを撮影"
        case .fullScreen: return "全画面を撮影"
        case .text: return "文字を読み取る"
        }
    }

    /// Control + Shift + 3 to 6 on the digit row.
    public var defaultShortcut: Shortcut {
        let (keyCode, label): (UInt16, String)
        switch self {
        case .fullScreen: (keyCode, label) = (20, "3")
        case .area: (keyCode, label) = (21, "4")
        case .window: (keyCode, label) = (23, "5")
        case .text: (keyCode, label) = (22, "6")
        }
        return Shortcut(keyCode: keyCode, modifiers: [.control, .shift], label: label)
    }
}
