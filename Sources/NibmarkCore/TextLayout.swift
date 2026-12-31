import CoreGraphics

/// A piece of recognized text and where it sits, in pixels with a bottom-left
/// origin.
public struct TextFragment: Equatable {
    public let text: String
    public let box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// Puts recognized fragments back into reading order.
public enum TextLayout {
    /// Fragments on the same visual line are joined left to right, and lines are
    /// separated by newlines from top to bottom.
    public static func string(from fragments: [TextFragment]) -> String {
        var rows: [[TextFragment]] = []
        for fragment in fragments.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let anchor = rows.last?.first,
               abs(anchor.box.midY - fragment.box.midY) < min(anchor.box.height, fragment.box.height) / 2 {
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.map(line).joined(separator: "\n")
    }

    private static func line(_ row: [TextFragment]) -> String {
        let ordered = row.sorted { $0.box.minX < $1.box.minX }
        var result = ""
        var previous: TextFragment?
        for fragment in ordered {
            if let previous, needsSpace(between: previous, and: fragment) {
                result += " "
            }
            result += fragment.text
            previous = fragment
        }
        return result
    }

    /// Japanese is written without spaces, so none is added where Japanese text
    /// was merely split into two close pieces.
    private static func needsSpace(between left: TextFragment, and right: TextFragment) -> Bool {
        guard let last = left.text.last, let first = right.text.first else { return false }
        let isClose = right.box.minX - left.box.maxX < min(left.box.height, right.box.height) / 2
        return !(isClose && isJapanese(last) && isJapanese(first))
    }

    private static func isJapanese(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3000...0x30FF, // punctuation and kana
                 0x3400...0x4DBF, 0x4E00...0x9FFF, // kanji
                 0xFF00...0xFFEF: // full-width forms
                return true
            default:
                return false
            }
        }
    }
}
