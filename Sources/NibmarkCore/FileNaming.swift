import Foundation

/// File names are made from a template: free text with `{日付}`, `{時刻}` and
/// `{アプリ名}` filled in.
public enum FileNaming {
    public static let dateToken = "{日付}"
    public static let timeToken = "{時刻}"
    public static let appToken = "{アプリ名}"
    public static let defaultTemplate = "{日付}_{時刻}_{アプリ名}"

    /// For example `2026-12-31_17-51-09_Safari`, without the extension.
    public static func baseName(
        template: String = defaultTemplate,
        date: Date,
        appName: String?,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: date)
        formatter.dateFormat = "HH-mm-ss"
        let time = formatter.string(from: date)

        // Spaces are awkward in terminals and links.
        let app = (appName ?? "").split(whereSeparator: \.isWhitespace).joined(separator: "-")
        var name = template
        if app.isEmpty {
            // Takes the separator in front with it, so none is left dangling.
            name = name.replacingOccurrences(
                of: "[_ -]?\\{アプリ名\\}",
                with: "",
                options: .regularExpression
            )
        }
        // The app name goes last so that nothing inside it is expanded.
        name = name
            .replacingOccurrences(of: dateToken, with: day)
            .replacingOccurrences(of: timeToken, with: time)
            .replacingOccurrences(of: appToken, with: app)
        if app.isEmpty, template.hasPrefix(appToken) {
            name = String(name.drop { "_- ".contains($0) })
        }

        name = sanitized(name)
        return name.isEmpty ? "\(day)_\(time)" : name
    }

    /// Makes `name` safe to use as a visible file name.
    private static func sanitized(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters).union(.newlines)
        var result = name.components(separatedBy: forbidden).joined(separator: "-")
        result = result.trimmingCharacters(in: .whitespaces)
        // The extension is added when saving.
        if result.lowercased().hasSuffix(".png") {
            result.removeLast(4)
        }
        // A leading dot would hide the file.
        result = String(result.drop { $0 == "." || $0 == " " })
        // The file system allows 255 bytes; leave room for a number and ".png".
        while result.utf8.count > 200 {
            result.removeLast()
        }
        return result
    }

    /// A template without any token names every capture the same, so saving
    /// replaces the file.
    public static func isFixedName(_ template: String) -> Bool {
        ![dateToken, timeToken, appToken].contains { template.contains($0) }
    }

    /// A URL in `directory` that does not overwrite an existing file.
    public static func availableURL(
        in directory: URL,
        baseName: String,
        exists: (URL) -> Bool
    ) -> URL {
        var url = directory.appendingPathComponent("\(baseName).png")
        var index = 2
        while exists(url) {
            url = directory.appendingPathComponent("\(baseName)-\(index).png")
            index += 1
        }
        return url
    }
}

/// The ready-made templates offered in the settings window.
public enum FileNamePreset: CaseIterable, Sendable {
    case dateAndApp
    case dateOnly
    case fixedName

    public var title: String {
        switch self {
        case .dateAndApp: return "日時+アプリ名"
        case .dateOnly: return "日時のみ"
        case .fixedName: return "固定の名前(image)"
        }
    }

    public var template: String {
        switch self {
        case .dateAndApp: return FileNaming.defaultTemplate
        case .dateOnly: return "{日付}_{時刻}"
        case .fixedName: return "image"
        }
    }
}
