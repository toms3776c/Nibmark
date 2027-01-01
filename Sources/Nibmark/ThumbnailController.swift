import AppKit
import NibmarkCore
import NibmarkEditor

/// What follows a capture: a floating preview in the lower-left corner with
/// copy and save buttons, or the editor if the user chose that.
@MainActor
final class ThumbnailController {
    private var panels: [ThumbnailPanel] = []
    private let limit = 4
    private let margin: CGFloat = 16
    private let editors = EditorPresenter()
    private let settings = SettingsStore()
    private let toasts = ToastController()
    private let history: HistoryStore
    private var clock: Timer?
    private let tick: TimeInterval = 0.5

    init(history: HistoryStore) {
        self.history = history
    }

    func present(_ capture: Capture, on screen: NSScreen) {
        history.record(capture, limit: settings.historyLimit)
        if settings.opensEditorAfterCapture {
            edit(capture, on: screen)
        } else {
            show(capture, on: screen)
        }
    }

    private func show(_ capture: Capture, on screen: NSScreen) {
        let panel = ThumbnailPanel(capture: capture, screen: screen)
        panel.onCopy = { [weak self, weak panel] in
            guard let panel else { return }
            self?.copy(capture, from: panel)
        }
        panel.onSave = { [weak self, weak panel] in
            guard let panel else { return }
            self?.save(capture, from: panel)
        }
        panel.onEdit = { [weak self, weak panel] in
            guard let panel else { return }
            // The thumbnail makes way for the editor.
            self?.close(panel)
            self?.edit(capture, on: panel.targetScreen)
        }
        panel.onClose = { [weak self, weak panel] in
            guard let panel else { return }
            self?.close(panel)
        }
        panels.insert(panel, at: 0)
        makeRoom()
        layout()
        panel.orderFrontRegardless()
        startClock()
    }

    /// Drops the oldest thumbnails beyond the limit. One that cannot be saved
    /// stays, and the next oldest goes instead.
    private func makeRoom() {
        for panel in panels.dropFirst().reversed() where panels.count > limit {
            dismiss(panel)
        }
    }

    /// Removes a thumbnail the user did not act on.
    private func dismiss(_ panel: ThumbnailPanel) {
        do {
            try CaptureExporter.keepBeforeDismissal(panel.capture, settings: settings)
            close(panel)
        } catch {
            // No alert: it would take over from whatever the user is doing. The
            // thumbnail stays until the user deals with it.
            panel.staysOnScreen = true
            toasts.show("自動保存できませんでした", detail: error.localizedDescription, on: panel.targetScreen, for: 6)
        }
    }

    /// Runs only while there are thumbnails. It is in the default run loop mode,
    /// so nothing disappears while a menu or an alert is open.
    private func startClock() {
        guard clock == nil else { return }
        clock = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advanceClock() }
        }
    }

    private func advanceClock() {
        let timeout = settings.thumbnailTimeout
        let mouse = NSEvent.mouseLocation
        for panel in panels where !panel.staysOnScreen {
            let isHeld = NSMouseInRect(mouse, panel.frame, false)
            if panel.countdown.advance(by: tick, isHeld: isHeld, timeout: timeout) {
                dismiss(panel)
            }
        }
    }

    private func layout() {
        var offsets: [CGDirectDisplayID: CGFloat] = [:]
        for panel in panels {
            let visible = panel.targetScreen.visibleFrame
            let id = panel.targetScreen.displayID ?? 0
            let offset = offsets[id] ?? margin
            panel.setFrameOrigin(NSPoint(x: visible.minX + margin, y: visible.minY + offset))
            offsets[id] = offset + panel.frame.height + 8
        }
    }

    private func close(_ panel: ThumbnailPanel) {
        panel.orderOut(nil)
        panels.removeAll { $0 === panel }
        if panels.isEmpty {
            clock?.invalidate()
            clock = nil
        }
        layout()
    }

    private func copy(_ capture: Capture, from panel: ThumbnailPanel) {
        if CaptureExporter.copy(capture) {
            close(panel)
        } else {
            NSSound.beep()
        }
    }

    private func save(_ capture: Capture, from panel: ThumbnailPanel) {
        do {
            try CaptureExporter.save(capture)
            close(panel)
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    /// The thumbnail is shown if the editor is closed without the image having
    /// been copied or saved, so that the capture is not lost.
    private func edit(_ capture: Capture, on screen: NSScreen) {
        openEditor(capture, on: screen) { [weak self] exported in
            guard !exported else { return }
            self?.show(capture, on: screen)
        }
    }

    /// Edits an image from the history. It stays there, so closing the editor
    /// leaves nothing behind.
    func editFromHistory(_ capture: Capture, on screen: NSScreen) {
        openEditor(capture, on: screen) { _ in }
    }

    private func openEditor(_ capture: Capture, on screen: NSScreen, onClose: @escaping (Bool) -> Void) {
        // One entry for each editor, updated as it copies or saves again.
        let edited = UUID()
        let history = history
        let settings = settings
        editors.open(capture, on: screen, onExport: { result in
            history.record(result, id: edited, isEdited: true, limit: settings.historyLimit)
        }, onClose: onClose)
    }

    var hasUnsavedEdits: Bool { editors.hasUnsavedEdits }
}

/// Lets the buttons react to the first click while another app is active.
private final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class ThumbnailPanel: NSPanel {
    let capture: Capture
    let targetScreen: NSScreen
    var countdown = ThumbnailCountdown()
    /// Set when automatic saving failed, so the capture is not lost.
    var staysOnScreen = false
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onEdit: (() -> Void)?
    var onClose: (() -> Void)?

    init(capture: Capture, screen: NSScreen) {
        self.capture = capture
        targetScreen = screen
        let size = NSSize(width: 240, height: 180)
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true

        let preview = NSImageView(frame: NSRect(x: 8, y: 44, width: 224, height: 128))
        preview.image = NSImage(cgImage: capture.image, size: capture.pointSize)
        preview.imageScaling = .scaleProportionallyUpOrDown
        background.addSubview(preview)

        let buttons: [(String, Selector, NSRect)] = [
            ("コピー", #selector(copyTapped), NSRect(x: 6, y: 8, width: 74, height: 28)),
            ("保存", #selector(saveTapped), NSRect(x: 80, y: 8, width: 62, height: 28)),
            ("編集", #selector(editTapped), NSRect(x: 142, y: 8, width: 60, height: 28)),
            ("✕", #selector(closeTapped), NSRect(x: 202, y: 8, width: 32, height: 28)),
        ]
        for (title, action, frame) in buttons {
            let button = FirstMouseButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.frame = frame
            background.addSubview(button)
        }
        contentView = background
    }

    @objc private func copyTapped() { onCopy?() }
    @objc private func saveTapped() { onSave?() }
    @objc private func editTapped() { onEdit?() }
    @objc private func closeTapped() { onClose?() }
}
