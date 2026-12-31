import AppKit
import NibmarkCore

public enum ExportError: LocalizedError {
    case encodingFailed

    public var errorDescription: String? { "画像を書き出せませんでした。" }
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

    @discardableResult
    public static func saveToDesktop(_ capture: Capture) throws -> URL {
        let desktop = try FileManager.default.url(
            for: .desktopDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )
        return try save(capture, in: desktop)
    }

    static func save(_ capture: Capture, in directory: URL) throws -> URL {
        guard let data = capture.pngData else { throw ExportError.encodingFailed }
        let url = FileNaming.availableURL(in: directory, baseName: FileNaming.baseName(for: Date())) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }
}
