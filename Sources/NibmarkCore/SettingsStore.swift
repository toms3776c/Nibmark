import Foundation

/// Everything the settings window can change, edited as a copy and written back
/// only when the user saves.
public struct SettingsDraft: Equatable {
    /// A capture without an entry has no shortcut.
    public var shortcuts: [CaptureMode: Shortcut]
    public var saveDirectory: URL?
    public var fileNameTemplate: String
    public var opensEditorAfterCapture: Bool
    public var thumbnailTimeout: ThumbnailTimeout
    public var savesDismissedThumbnails: Bool
    public var historyLimit: HistoryLimit
    /// Kept by the system rather than `SettingsStore`, which leaves it alone.
    public var launchesAtLogin: Bool

    /// The settings of a fresh install.
    public init() {
        shortcuts = [:]
        for mode in CaptureMode.allCases {
            shortcuts[mode] = mode.defaultShortcut
        }
        saveDirectory = nil
        fileNameTemplate = FileNaming.defaultTemplate
        opensEditorAfterCapture = false
        thumbnailTimeout = .thirtySeconds
        savesDismissedThumbnails = true
        historyLimit = .fifty
        launchesAtLogin = false
    }

    /// The other capture already using this key press.
    public func conflict(with shortcut: Shortcut, for mode: CaptureMode) -> CaptureMode? {
        CaptureMode.allCases.first { $0 != mode && shortcuts[$0]?.matches(shortcut) == true }
    }
}

/// The saved settings, kept in user defaults.
public struct SettingsStore {
    private let defaults: UserDefaults
    private static let saveDirectoryKey = "saveDirectory"
    private static let fileNameTemplateKey = "fileNameTemplate"
    private static let opensEditorKey = "opensEditorAfterCapture"

    private static let thumbnailTimeoutKey = "thumbnailTimeout"
    private static let savesDismissedKey = "savesDismissedThumbnails"
    private static let historyLimitKey = "historyLimit"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Wraps the shortcut so that "none" can be told apart from "never set".
    private struct Entry: Codable {
        let shortcut: Shortcut?
    }

    private static func key(_ mode: CaptureMode) -> String {
        "shortcut.\(mode.rawValue)"
    }

    /// Nil when the user removed the shortcut.
    public func shortcut(for mode: CaptureMode) -> Shortcut? {
        guard
            let data = defaults.data(forKey: Self.key(mode)),
            let entry = try? JSONDecoder().decode(Entry.self, from: data)
        else { return mode.defaultShortcut }
        return entry.shortcut
    }

    public var shortcuts: [CaptureMode: Shortcut] {
        var result: [CaptureMode: Shortcut] = [:]
        for mode in CaptureMode.allCases {
            result[mode] = shortcut(for: mode)
        }
        return result
    }

    public func setShortcut(_ shortcut: Shortcut?, for mode: CaptureMode) {
        guard let data = try? JSONEncoder().encode(Entry(shortcut: shortcut)) else { return }
        defaults.set(data, forKey: Self.key(mode))
    }

    /// The other capture already using this key press.
    public func conflict(with shortcut: Shortcut, for mode: CaptureMode) -> CaptureMode? {
        draft.conflict(with: shortcut, for: mode)
    }

    /// The folder the user picked, or nil for the Desktop.
    public var customSaveDirectory: URL? {
        defaults.string(forKey: Self.saveDirectoryKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    public func setSaveDirectory(_ url: URL?) {
        if let url {
            defaults.set(url.path, forKey: Self.saveDirectoryKey)
        } else {
            defaults.removeObject(forKey: Self.saveDirectoryKey)
        }
    }

    public func saveDirectory() throws -> URL {
        if let custom = customSaveDirectory { return custom }
        return try FileManager.default.url(
            for: .desktopDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )
    }

    public var fileNameTemplate: String {
        defaults.string(forKey: Self.fileNameTemplateKey) ?? FileNaming.defaultTemplate
    }

    /// A blank template goes back to the default.
    public func setFileNameTemplate(_ template: String) {
        if template.trimmingCharacters(in: .whitespaces).isEmpty {
            defaults.removeObject(forKey: Self.fileNameTemplateKey)
        } else {
            defaults.set(template, forKey: Self.fileNameTemplateKey)
        }
    }

    /// Whether a capture goes straight to the editor instead of the thumbnail.
    public var opensEditorAfterCapture: Bool {
        defaults.bool(forKey: Self.opensEditorKey)
    }

    public func setOpensEditorAfterCapture(_ opens: Bool) {
        defaults.set(opens, forKey: Self.opensEditorKey)
    }

    public var thumbnailTimeout: ThumbnailTimeout {
        (defaults.object(forKey: Self.thumbnailTimeoutKey) as? Int)
            .flatMap(ThumbnailTimeout.init) ?? .thirtySeconds
    }

    public func setThumbnailTimeout(_ timeout: ThumbnailTimeout) {
        defaults.set(timeout.rawValue, forKey: Self.thumbnailTimeoutKey)
    }

    /// Whether a thumbnail that goes away without being asked to is saved first.
    public var savesDismissedThumbnails: Bool {
        defaults.object(forKey: Self.savesDismissedKey) as? Bool ?? true
    }

    public func setSavesDismissedThumbnails(_ saves: Bool) {
        defaults.set(saves, forKey: Self.savesDismissedKey)
    }

    public var historyLimit: HistoryLimit {
        (defaults.object(forKey: Self.historyLimitKey) as? Int)
            .flatMap(HistoryLimit.init) ?? .fifty
    }

    public func setHistoryLimit(_ limit: HistoryLimit) {
        defaults.set(limit.rawValue, forKey: Self.historyLimitKey)
    }

    public var draft: SettingsDraft {
        var draft = SettingsDraft()
        draft.shortcuts = shortcuts
        draft.saveDirectory = customSaveDirectory
        draft.fileNameTemplate = fileNameTemplate
        draft.opensEditorAfterCapture = opensEditorAfterCapture
        draft.thumbnailTimeout = thumbnailTimeout
        draft.savesDismissedThumbnails = savesDismissedThumbnails
        draft.historyLimit = historyLimit
        return draft
    }

    /// Writes only what differs, so an untouched setting keeps following the default.
    public func save(_ draft: SettingsDraft) {
        let old = self.draft
        for mode in CaptureMode.allCases where draft.shortcuts[mode] != old.shortcuts[mode] {
            setShortcut(draft.shortcuts[mode], for: mode)
        }
        if draft.saveDirectory?.path != old.saveDirectory?.path {
            setSaveDirectory(draft.saveDirectory)
        }
        if draft.fileNameTemplate != old.fileNameTemplate {
            setFileNameTemplate(draft.fileNameTemplate)
        }
        if draft.opensEditorAfterCapture != old.opensEditorAfterCapture {
            setOpensEditorAfterCapture(draft.opensEditorAfterCapture)
        }
        if draft.thumbnailTimeout != old.thumbnailTimeout {
            setThumbnailTimeout(draft.thumbnailTimeout)
        }
        if draft.savesDismissedThumbnails != old.savesDismissedThumbnails {
            setSavesDismissedThumbnails(draft.savesDismissedThumbnails)
        }
        if draft.historyLimit != old.historyLimit {
            setHistoryLimit(draft.historyLimit)
        }
    }

    public func reset() {
        CaptureMode.allCases.forEach { defaults.removeObject(forKey: Self.key($0)) }
        setSaveDirectory(nil)
        defaults.removeObject(forKey: Self.fileNameTemplateKey)
        defaults.removeObject(forKey: Self.opensEditorKey)
        defaults.removeObject(forKey: Self.thumbnailTimeoutKey)
        defaults.removeObject(forKey: Self.savesDismissedKey)
        defaults.removeObject(forKey: Self.historyLimitKey)
    }
}
