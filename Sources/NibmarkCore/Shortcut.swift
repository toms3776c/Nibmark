/// A key with its modifiers, as recorded in the settings window.
public struct Shortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    /// The virtual key code, which does not depend on the keyboard layout.
    public let keyCode: UInt16
    public let modifiers: Modifiers
    /// What the key printed when it was recorded.
    public let label: String

    public init(keyCode: UInt16, modifiers: Modifiers, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    /// Modifiers in the order macOS menus show them, then the key.
    public var displayString: String {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + label
    }

    /// Whether both are the same key press, whatever their labels.
    public func matches(_ other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    /// Why this cannot be a global shortcut, or nil if it can.
    public var rejectionReason: String? {
        if Self.functionKeyCodes.contains(keyCode) { return nil }
        if modifiers.isDisjoint(with: [.control, .option, .command]) {
            return "⌘・⌃・⌥ のいずれかと組み合わせてください"
        }
        // Taking these over would break editing in every app.
        let reserved: Set<String> = ["A", "C", "Q", "S", "V", "W", "X", "Z"]
        if reserved.contains(label), modifiers == .command || (label == "Z" && modifiers == [.command, .shift]) {
            return "\(displayString) はほかのアプリの基本操作に使われます"
        }
        return nil
    }

    /// F1 to F20.
    public static let functionKeyCodes: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
}
