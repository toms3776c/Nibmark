import AppKit
import ImageIO

/// How many past captures are kept. The raw value is the number of images.
public enum HistoryLimit: Int, CaseIterable, Sendable {
    case off = 0
    case twenty = 20
    case fifty = 50
    case hundred = 100

    public var title: String {
        self == .off ? "残さない" : "\(rawValue)枚"
    }
}

/// One image in the history.
public struct HistoryEntry: Codable, Equatable, Sendable {
    public let id: UUID
    /// When the screen was captured.
    public let date: Date
    /// When this image went into the history, which orders the list.
    public let recordedAt: Date
    public let appName: String?
    public let scale: Double
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// An annotated image, kept beside the capture it was made from.
    public let isEdited: Bool
}

/// Past captures, so that one that was closed or disappeared can be opened
/// again. Each is a PNG with a JSON file describing it.
///
/// Everything runs in order on one queue: writing returns at once, and reading
/// waits for the writing before it.
public final class HistoryStore: Sendable {
    public static let maximumAge: TimeInterval = 30 * 24 * 60 * 60

    public let directory: URL
    private let queue = DispatchQueue(label: "com.toms3776c.nibmark.history", qos: .utility)

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Nibmark/History", isDirectory: true)
    }

    public init(directory: URL = HistoryStore.defaultDirectory) {
        self.directory = directory
    }

    /// Adds `capture`, replacing the entry with the same `id`, then drops what
    /// is beyond `limit`. Does nothing when the history is off.
    public func record(
        _ capture: Capture,
        id: UUID = UUID(),
        isEdited: Bool = false,
        limit: HistoryLimit,
        now: Date = Date()
    ) {
        guard limit != .off else { return }
        queue.async { [self] in
            do {
                try write(capture, id: id, isEdited: isEdited, now: now)
            } catch {
                NSLog("Nibmark: could not add to the history: %@", error.localizedDescription)
            }
            removeExcess(limit: limit, now: now)
        }
    }

    /// Newest first, without those past their age.
    public func entries(now: Date = Date()) -> [HistoryEntry] {
        queue.sync { [self] in
            stored().filter { now.timeIntervalSince($0.recordedAt) < Self.maximumAge }
        }
    }

    /// Nil if the image has gone or cannot be read.
    public func capture(for entry: HistoryEntry) -> Capture? {
        queue.sync { [self] in
            guard
                let source = CGImageSourceCreateWithURL(imageURL(entry.id) as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { return nil }
            return Capture(image: image, scale: CGFloat(entry.scale), date: entry.date, appName: entry.appName)
        }
    }

    /// A small copy for the list, made without decoding the whole image.
    public func thumbnail(for entry: HistoryEntry, maxPixels: Int) -> CGImage? {
        queue.sync { [self] in
            guard let source = CGImageSourceCreateWithURL(imageURL(entry.id) as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }

    public func remove(_ ids: [UUID]) {
        queue.async { [self] in ids.forEach(delete) }
    }

    public func removeAll() {
        queue.async { [self] in storedIDs().forEach(delete) }
    }

    /// Applies the limit and the age. Turning the history off empties it.
    public func prune(limit: HistoryLimit, now: Date = Date()) {
        queue.async { [self] in removeExcess(limit: limit, now: now) }
    }

    /// Waits for writing to finish, as before quitting.
    public func flush() {
        queue.sync {}
    }

    private func imageURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).png")
    }

    private func infoURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    private func write(_ capture: Capture, id: UUID, isEdited: Bool, now: Date) throws {
        guard let data = capture.pngData else { throw CocoaError(.fileWriteUnknown) }
        let entry = HistoryEntry(
            id: id,
            date: capture.date,
            recordedAt: now,
            appName: capture.appName,
            scale: Double(capture.scale),
            pixelWidth: capture.image.width,
            pixelHeight: capture.image.height,
            isEdited: isEdited
        )
        // Screenshots can show anything, so other users get no access.
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        for (data, url) in [(data, imageURL(id)), (try JSONEncoder().encode(entry), infoURL(id))] {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    /// The names this store made. Other files in the folder are left alone.
    private func storedIDs() -> Set<UUID> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(names.compactMap { name in
            let file = name as NSString
            guard ["png", "json"].contains(file.pathExtension) else { return nil }
            return UUID(uuidString: file.deletingPathExtension)
        })
    }

    private func stored() -> [HistoryEntry] {
        storedIDs().compactMap { id in
            guard
                let data = try? Data(contentsOf: infoURL(id)),
                let entry = try? JSONDecoder().decode(HistoryEntry.self, from: data),
                entry.id == id,
                FileManager.default.fileExists(atPath: imageURL(id).path)
            else { return nil }
            return entry
        }
        .sorted { $0.recordedAt > $1.recordedAt }
    }

    private func removeExcess(limit: HistoryLimit, now: Date) {
        let kept = stored()
            .filter { now.timeIntervalSince($0.recordedAt) < Self.maximumAge }
            .prefix(limit.rawValue)
        // Also clears away half-written entries.
        storedIDs().subtracting(kept.map(\.id)).forEach(delete)
    }

    private func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: infoURL(id))
        try? FileManager.default.removeItem(at: imageURL(id))
    }
}
