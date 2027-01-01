import AppKit
import NibmarkCore

public enum ExportError: LocalizedError {
    case encodingFailed
    case folderMissing(URL)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "画像を書き出せませんでした。"
        case .folderMissing(let url):
            return "保存先のフォルダが見つかりません: \(url.path)\nメニューの「設定…」で保存先を選び直してください。"
        }
    }
}

/// Copying and saving, shared by the thumbnail and the editor.
@MainActor
public enum CaptureExporter {
    public static func copy(_ capture: Capture, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let data = capture.pngData else { return false }
        pasteboard.clearContents()
        return pasteboard.setData(data, forType: .png)
    }

    public static func copy(text: String, to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    /// Saves into the folder, and under the name, chosen in the settings.
    @discardableResult
    public static func save(_ capture: Capture, settings: SettingsStore = SettingsStore()) throws -> URL {
        try save(capture, in: settings.saveDirectory(), template: settings.fileNameTemplate)
    }

    /// For a thumbnail that is about to go away by itself: saves the capture if
    /// the settings ask for it. Throws when it could not be saved, in which case
    /// the thumbnail has to stay.
    public static func keepBeforeDismissal(_ capture: Capture, settings: SettingsStore = SettingsStore()) throws {
        guard settings.savesDismissedThumbnails else { return }
        try save(capture, settings: settings)
    }

    static func save(
        _ capture: Capture,
        in directory: URL,
        template: String = FileNaming.defaultTemplate
    ) throws -> URL {
        // A missing folder is reported rather than recreated: it may be on a
        // drive that is not connected.
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { throw ExportError.folderMissing(directory) }
        guard let data = capture.pngData else { throw ExportError.encodingFailed }
        let name = FileNaming.baseName(template: template, date: capture.date, appName: capture.appName)
        let url: URL
        if FileNaming.isFixedName(template) {
            // Atomic, so a failed write leaves the old file as it was.
            url = directory.appendingPathComponent("\(name).png")
            try data.write(to: url, options: .atomic)
        } else {
            url = FileNaming.availableURL(in: directory, baseName: name) {
                FileManager.default.fileExists(atPath: $0.path)
            }
            try data.write(to: url, options: .withoutOverwriting)
        }
        return url
    }
}
