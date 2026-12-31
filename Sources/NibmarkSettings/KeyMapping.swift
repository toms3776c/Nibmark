import AppKit
import NibmarkCore

/// Translation between key events, shortcuts and menu items.
public enum KeyMapping {
    /// Keys that print nothing, with their label and menu key equivalent.
    private static let special: [UInt16: (label: String, equivalent: String)] = {
        var keys: [UInt16: (label: String, equivalent: String)] = [
            36: ("↩", "\r"),
            48: ("⇥", "\t"),
            49: ("Space", " "),
            51: ("⌫", "\u{8}"),
            53: ("⎋", "\u{1B}"),
            76: ("⌤", "\u{3}"),
            115: ("↖", "\u{F729}"),
            116: ("⇞", "\u{F72C}"),
            117: ("⌦", "\u{F728}"),
            119: ("↘", "\u{F72B}"),
            121: ("⇟", "\u{F72D}"),
            123: ("←", "\u{F702}"),
            124: ("→", "\u{F703}"),
            125: ("↓", "\u{F701}"),
            126: ("↑", "\u{F700}"),
        ]
        for (index, keyCode) in Shortcut.functionKeyCodes.enumerated() {
            let scalar = Unicode.Scalar(0xF704 + index)!
            keys[keyCode] = ("F\(index + 1)", String(Character(scalar)))
        }
        return keys
    }()

    public static func modifiers(from flags: NSEvent.ModifierFlags) -> Shortcut.Modifiers {
        var result: Shortcut.Modifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }

    public static func flags(from modifiers: Shortcut.Modifiers) -> NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.command) { result.insert(.command) }
        return result
    }

    /// `characters` is what the key prints without any modifier.
    static func shortcut(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) -> Shortcut? {
        guard let label = special[keyCode]?.label ?? characters?.uppercased(), !label.isEmpty else { return nil }
        return Shortcut(keyCode: keyCode, modifiers: modifiers(from: flags), label: label)
    }

    static func shortcut(from event: NSEvent) -> Shortcut? {
        shortcut(
            keyCode: event.keyCode,
            flags: event.modifierFlags,
            characters: event.characters(byApplyingModifiers: [])
        )
    }

    public static func menuKeyEquivalent(for shortcut: Shortcut) -> String {
        special[shortcut.keyCode]?.equivalent ?? shortcut.label.lowercased()
    }
}
