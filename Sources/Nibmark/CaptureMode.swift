import Carbon.HIToolbox

enum CaptureMode: UInt32, CaseIterable {
    case area = 1
    case window = 2
    case fullScreen = 3
    case text = 4

    var title: String {
        switch self {
        case .area: return "範囲を撮影"
        case .window: return "ウィンドウを撮影"
        case .fullScreen: return "全画面を撮影"
        case .text: return "文字を読み取る"
        }
    }

    /// Shortcuts are Control + Shift + this digit.
    var keyEquivalent: String {
        switch self {
        case .fullScreen: return "3"
        case .area: return "4"
        case .window: return "5"
        case .text: return "6"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .fullScreen: return UInt32(kVK_ANSI_3)
        case .area: return UInt32(kVK_ANSI_4)
        case .window: return UInt32(kVK_ANSI_5)
        case .text: return UInt32(kVK_ANSI_6)
        }
    }
}
