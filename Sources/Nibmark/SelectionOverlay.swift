import AppKit
import NibmarkCore

/// Borderless panel that takes key events without activating the app, so the
/// window being captured keeps its active appearance.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(screen: NSScreen, view: NSView) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        setFrame(screen.frame, display: false)
        contentView = view
        makeFirstResponder(view)
    }
}

class OverlayView: NSView {
    var onCancel: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        window?.makeKey()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onCancel?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }
}

/// Drag to select an area of a frozen copy of the screen.
final class AreaSelectionView: OverlayView {
    /// Receives the cropped image and the selection in this view's coordinates.
    var onSelect: ((Capture, CGRect) -> Void)?

    private let capture: Capture
    private var start: CGPoint?
    private var current: CGPoint?
    private var pointer: CGPoint?

    init(capture: Capture, size: NSSize) {
        self.capture = capture
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private var selection: CGRect? {
        guard let start, let current else { return nil }
        return Geometry.rect(from: start, to: current)
    }

    override func draw(_ dirtyRect: NSRect) {
        let image = NSImage(cgImage: capture.image, size: bounds.size)
        image.draw(in: bounds)

        let shade = NSBezierPath(rect: bounds)
        if let selection {
            shade.append(NSBezierPath(rect: selection))
            shade.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.3).setFill()
        shade.fill()

        if let selection {
            NSColor.white.setStroke()
            NSBezierPath(rect: selection).stroke()
            drawSizeLabel(for: selection)
        } else if let pointer {
            NSColor.white.withAlphaComponent(0.8).setFill()
            NSRect(x: pointer.x, y: 0, width: 1, height: bounds.height).fill()
            NSRect(x: 0, y: pointer.y, width: bounds.width, height: 1).fill()
        }
    }

    private func drawSizeLabel(for selection: CGRect) {
        let text = "\(Int(selection.width)) × \(Int(selection.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        var origin = CGPoint(x: selection.maxX - size.width - 4, y: selection.minY - size.height - 6)
        if origin.y < 4 { origin.y = selection.minY + 6 }
        origin.x = max(4, origin.x)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(
            roundedRect: NSRect(origin: origin, size: size).insetBy(dx: -4, dy: -2),
            xRadius: 4,
            yRadius: 4
        ).fill()
        text.draw(at: origin, withAttributes: attributes)
    }

    override func mouseMoved(with event: NSEvent) {
        pointer = location(of: event)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        start = location(of: event)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = location(of: event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current = location(of: event)
        defer {
            start = nil
            current = nil
            needsDisplay = true
        }
        // A plain click is not a selection; keep waiting for a drag.
        guard let selection, selection.width >= 3, selection.height >= 3 else { return }
        let crop = Geometry.pixelCropRect(
            selection: selection,
            viewSize: bounds.size,
            imageSize: CGSize(width: capture.image.width, height: capture.image.height)
        )
        guard let image = capture.image.cropping(to: crop) else { return }
        onSelect?(capture.replacingImage(image), selection)
    }
}

/// Highlights the window under the pointer and picks it on click.
final class WindowSelectionView: OverlayView {
    struct Target {
        let windowID: CGWindowID
        /// In this view's coordinates.
        let frame: CGRect
    }

    var onSelect: ((CGWindowID) -> Void)?

    /// Ordered front to back.
    private let targets: [Target]
    private var highlighted: Target?

    init(targets: [Target], size: NSSize) {
        self.targets = targets
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        // Fully transparent pixels would let clicks fall through the panel.
        NSColor.black.withAlphaComponent(0.05).setFill()
        bounds.fill()

        guard let highlighted else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.3).setFill()
        highlighted.frame.fill(using: .sourceOver)
        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(rect: highlighted.frame)
        border.lineWidth = 2
        border.stroke()
    }

    private func highlight(at point: CGPoint) {
        highlighted = targets.first { $0.frame.contains(point) }
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        highlight(at: location(of: event))
    }

    override func mouseExited(with event: NSEvent) {
        highlighted = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        highlight(at: location(of: event))
    }

    override func mouseUp(with event: NSEvent) {
        highlight(at: location(of: event))
        if let highlighted {
            onSelect?(highlighted.windowID)
        }
    }
}
