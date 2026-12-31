import AppKit

/// A short notice near the bottom of a screen that goes away by itself.
@MainActor
final class ToastController {
    private var panel: NSPanel?
    private var dismissal: DispatchWorkItem?

    /// Replaces any notice on show. With no `duration` it stays until replaced.
    func show(_ title: String, detail: String? = nil, on screen: NSScreen, for duration: TimeInterval? = nil) {
        hide()

        let width: CGFloat = 360
        let inset: CGFloat = 14
        var labels = [label(title, font: .boldSystemFont(ofSize: 13), lines: 1)]
        if let detail {
            labels.append(label(detail, font: .systemFont(ofSize: 12), lines: 3))
        }
        let stack = NSStackView(views: labels)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        for view in labels {
            view.widthAnchor.constraint(equalToConstant: width - inset * 2).isActive = true
        }
        let size = NSSize(width: width, height: stack.fittingSize.height)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        stack.frame = background.bounds
        background.addSubview(stack)
        panel.contentView = background

        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - width / 2, y: visible.minY + 48))
        panel.orderFrontRegardless()
        self.panel = panel

        guard let duration else { return }
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func hide() {
        dismissal?.cancel()
        dismissal = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func label(_ text: String, font: NSFont, lines: Int) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = font
        field.isSelectable = false
        field.maximumNumberOfLines = lines
        field.cell?.truncatesLastVisibleLine = true
        return field
    }
}
