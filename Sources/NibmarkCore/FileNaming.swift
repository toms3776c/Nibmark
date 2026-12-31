import Foundation

public enum FileNaming {
    /// For example `Nibmark 2026-12-31 17.51.09.png`.
    public static func baseName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Nibmark \(formatter.string(from: date))"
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
            url = directory.appendingPathComponent("\(baseName) (\(index)).png")
            index += 1
        }
        return url
    }
}
