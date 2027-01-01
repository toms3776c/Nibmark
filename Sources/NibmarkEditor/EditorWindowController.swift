import AppKit
import NibmarkCore

/// Keeps the open editor windows.
@MainActor
public final class EditorPresenter {
    private var editors: [EditorWindowController] = []

    public init() {}

    public var hasUnsavedEdits: Bool { editors.contains { $0.hasUnsavedEdits } }

    /// `onExport` receives the annotated image each time it is copied or saved,
    /// and `onClose` whether that ever happened.
    public func open(
        _ capture: Capture,
        on screen: NSScreen,
        onExport: @escaping (Capture) -> Void,
        onClose: @escaping (Bool) -> Void
    ) {
        let editor = EditorWindowController(capture: capture, screen: screen)
        editor.onExport = onExport
        editor.onClose = { [weak self, weak editor] exported in
            self?.editors.removeAll { $0 === editor }
            onClose(exported)
        }
        editors.append(editor)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
        editor.window?.makeKeyAndOrderFront(nil)
        // Straight after a shortcut another app is still active, and macOS may
        // not hand over activation. The window must not open behind it.
        editor.window?.orderFrontRegardless()
    }
}

/// One annotation editor window.
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    var onClose: ((Bool) -> Void)?
    var onExport: ((Capture) -> Void)?

    let canvas: EditorCanvasView
    private let tools: NSSegmentedControl
    private let colors: NSSegmentedControl
    private let undoButton: NSButton
    private let redoButton: NSButton
    private let status = NSTextField(labelWithString: "")
    private var exported: [Annotation]?

    private static let toolbarHeight: CGFloat = 44

    init(capture: Capture, screen: NSScreen?) {
        canvas = EditorCanvasView(capture: capture)
        tools = NSSegmentedControl(
            labels: EditorTool.allCases.map(\.title),
            trackingMode: .selectOne,
            target: nil,
            action: nil
        )
        colors = NSSegmentedControl(
            images: AnnotationColor.allCases.map(Self.swatch),
            trackingMode: .selectOne,
            target: nil,
            action: nil
        )
        undoButton = NSButton(title: "取り消す", target: nil, action: nil)
        redoButton = NSButton(title: "やり直す", target: nil, action: nil)

        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let size = capture.pointSize
        let content = NSSize(
            width: min(max(size.width, 1150), visible.width * 0.9),
            height: min(max(size.height, 320), visible.height * 0.85) + Self.toolbarHeight
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: content),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Nibmark 注釈"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 1150, height: 320)
        window.setFrameOrigin(NSPoint(
            x: visible.midX - window.frame.width / 2,
            y: visible.midY - window.frame.height / 2
        ))
        super.init(window: window)
        window.delegate = self
        buildContent(in: window, size: content)
        update()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var hasUnsavedEdits: Bool {
        let current = canvas.history.annotations
        return canvas.hasPendingText || (!current.isEmpty && current != exported)
    }

    private func buildContent(in window: NSWindow, size: NSSize) {
        tools.selectedSegment = canvas.tool.rawValue
        tools.target = self
        tools.action = #selector(toolChanged)
        colors.selectedSegment = canvas.color.rawValue
        colors.target = self
        colors.action = #selector(colorChanged)
        undoButton.target = canvas
        undoButton.action = #selector(EditorCanvasView.undo(_:))
        redoButton.target = canvas
        redoButton.action = #selector(EditorCanvasView.redo(_:))
        let copy = NSButton(title: "コピー", target: self, action: #selector(copyImage))
        let save = NSButton(title: "保存", target: self, action: #selector(saveImage))
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let bar = NSStackView(views: [tools, colors, undoButton, redoButton, status, copy, save])
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        bar.frame = NSRect(x: 0, y: size.height - Self.toolbarHeight, width: size.width, height: Self.toolbarHeight)
        bar.autoresizingMask = [.width, .minYMargin]

        canvas.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height - Self.toolbarHeight)
        canvas.autoresizingMask = [.width, .height]
        canvas.onChange = { [weak self] in self?.update() }
        canvas.onToolKey = { [weak self] tool in self?.tools.selectedSegment = tool.rawValue }
        canvas.onColorPicked = { [weak self] color in self?.colors.selectedSegment = color.rawValue }
        canvas.onCopy = { [weak self] in self?.copyImage() }
        canvas.onSave = { [weak self] in self?.saveImage() }

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.addSubview(canvas)
        content.addSubview(bar)
        window.contentView = content
        window.initialFirstResponder = canvas
        window.makeFirstResponder(canvas)
    }

    private static func swatch(_ color: AnnotationColor) -> NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            NSColor(cgColor: color.cgColor)?.setFill()
            circle.fill()
            NSColor.gray.setStroke()
            circle.stroke()
            return true
        }
    }

    private func update() {
        undoButton.isEnabled = canvas.history.canUndo
        redoButton.isEnabled = canvas.history.canRedo
        status.stringValue = ""
        window?.isDocumentEdited = hasUnsavedEdits
    }

    @objc private func toolChanged() {
        guard let tool = EditorTool(rawValue: tools.selectedSegment) else { return }
        canvas.tool = tool
    }

    @objc private func colorChanged() {
        guard let color = AnnotationColor(rawValue: colors.selectedSegment) else { return }
        canvas.applyColor(color)
    }

    /// The image as shown, including text still being typed.
    private func renderedCapture() -> Capture? {
        canvas.commitText()
        return canvas.renderer.render(canvas.history.annotations)
    }

    @objc private func copyImage() {
        guard let capture = renderedCapture(), CaptureExporter.copy(capture) else { return NSSound.beep() }
        markExported(capture, "コピーしました")
    }

    @objc private func saveImage() {
        do {
            guard let capture = renderedCapture() else { throw ExportError.encodingFailed }
            let url = try CaptureExporter.save(capture)
            markExported(capture, "保存しました: \(url.lastPathComponent)")
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func markExported(_ capture: Capture, _ message: String) {
        // Without annotations it is the image that was opened, unless an
        // annotated one went out before and no longer matches.
        if !canvas.history.annotations.isEmpty || exported?.isEmpty == false {
            onExport?(capture)
        }
        exported = canvas.history.annotations
        status.stringValue = message
        window?.isDocumentEdited = false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canvas.commitText()
        guard hasUnsavedEdits else { return true }
        let alert = NSAlert()
        alert.messageText = "注釈を破棄しますか?"
        alert.informativeText = "コピーも保存もしていない注釈があります。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "破棄")
        return alert.runModal() == .alertSecondButtonReturn
    }

    func windowWillClose(_ notification: Notification) {
        onClose?(exported != nil)
        onClose = nil
    }
}
