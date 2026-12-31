import AppKit
import NibmarkCore

/// Floating previews in the lower-left corner with copy and save buttons.
@MainActor
final class ThumbnailController {
    private var panels: [ThumbnailPanel] = []
    private let limit = 4
    private let margin: CGFloat = 16

    func show(_ capture: Capture, on screen: NSScreen) {
        let panel = ThumbnailPanel(capture: capture, screen: screen)
        panel.onCopy = { [weak self, weak panel] in
            guard let panel else { return }
            self?.copy(capture, from: panel)
        }
        panel.onSave = { [weak self, weak panel] in
            guard let panel else { return }
            self?.save(capture, from: panel)
        }
        panel.onClose = { [weak self, weak panel] in
            guard let panel else { return }
            self?.close(panel)
        }
        panels.insert(panel, at: 0)
        if panels.count > limit, let oldest = panels.last {
            close(oldest)
        }
        layout()
        panel.orderFrontRegardless()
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
        layout()
    }

    private func copy(_ capture: Capture, from panel: ThumbnailPanel) {
        guard let data = capture.pngData else { return NSSound.beep() }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setData(data, forType: .png) {
            close(panel)
        } else {
            NSSound.beep()
        }
    }

    private func save(_ capture: Capture, from panel: ThumbnailPanel) {
        guard let data = capture.pngData else { return NSSound.beep() }
        do {
            let desktop = try FileManager.default.url(
                for: .desktopDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: false
            )
            let url = FileNaming.availableURL(in: desktop, baseName: FileNaming.baseName(for: Date())) {
                FileManager.default.fileExists(atPath: $0.path)
            }
            try data.write(to: url, options: .withoutOverwriting)
            close(panel)
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }
}

/// Lets the buttons react to the first click while another app is active.
private final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class ThumbnailPanel: NSPanel {
    let targetScreen: NSScreen
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onClose: (() -> Void)?

    init(capture: Capture, screen: NSScreen) {
        targetScreen = screen
        let size = NSSize(width: 220, height: 180)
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

        let preview = NSImageView(frame: NSRect(x: 8, y: 44, width: 204, height: 128))
        preview.image = NSImage(cgImage: capture.image, size: capture.pointSize)
        preview.imageScaling = .scaleProportionallyUpOrDown
        background.addSubview(preview)

        let buttons: [(String, Selector, NSRect)] = [
            ("コピー", #selector(copyTapped), NSRect(x: 8, y: 8, width: 86, height: 28)),
            ("保存", #selector(saveTapped), NSRect(x: 98, y: 8, width: 76, height: 28)),
            ("✕", #selector(closeTapped), NSRect(x: 178, y: 8, width: 34, height: 28)),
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
    @objc private func closeTapped() { onClose?() }
}
