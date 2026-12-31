import AppKit
import NibmarkCore

enum EditorTool: Int, CaseIterable {
    case arrow, box, text, mosaic

    var title: String {
        switch self {
        case .arrow: return "矢印 (A)"
        case .box: return "枠 (R)"
        case .text: return "文字 (T)"
        case .mosaic: return "ぼかし (B)"
        }
    }

    var key: String {
        switch self {
        case .arrow: return "a"
        case .box: return "r"
        case .text: return "t"
        case .mosaic: return "b"
        }
    }
}

/// Shows the image scaled to fit and turns mouse input into annotations.
final class EditorCanvasView: NSView, NSTextFieldDelegate, NSMenuItemValidation {
    let renderer: AnnotationRenderer
    private(set) var history = AnnotationHistory()
    var color = AnnotationColor.red {
        didSet { textField?.textColor = NSColor(cgColor: color.cgColor) }
    }
    var tool = EditorTool.arrow {
        didSet {
            commitText()
            window?.invalidateCursorRects(for: self)
        }
    }

    var onChange: (() -> Void)?
    var onToolKey: ((EditorTool) -> Void)?
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?

    private var dragStart: CGPoint?
    private var draft: Annotation?
    private(set) var textField: NSTextField?
    private var textTopLeft = CGPoint.zero

    init(capture: Capture) {
        renderer = AnnotationRenderer(capture: capture)
        super.init(frame: NSRect(origin: .zero, size: capture.pointSize))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Layout

    /// Where the image is drawn, in view coordinates. Never larger than the
    /// size it had on screen.
    var imageFrame: CGRect {
        let size = renderer.capture.pointSize
        let fit = min(1, bounds.width / size.width, bounds.height / size.height)
        let shown = CGSize(width: size.width * fit, height: size.height * fit)
        return CGRect(
            x: (bounds.width - shown.width) / 2,
            y: (bounds.height - shown.height) / 2,
            width: shown.width,
            height: shown.height
        )
    }

    private var pointsPerPixel: CGFloat {
        max(imageFrame.width / renderer.imageRect.width, .ulpOfOne)
    }

    private func imagePoint(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        let frame = imageFrame
        let x = (point.x - frame.minX) / pointsPerPixel
        let y = (point.y - frame.minY) / pointsPerPixel
        return CGPoint(
            x: min(max(x, 0), renderer.imageRect.width),
            y: min(max(y, 0), renderer.imageRect.height)
        )
    }

    override func resetCursorRects() {
        addCursorRect(imageFrame, cursor: tool == .text ? .iBeam : .crosshair)
    }

    override func setFrameSize(_ newSize: NSSize) {
        commitText()
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.underPageBackgroundColor.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: imageFrame.minX, y: imageFrame.minY)
        context.scaleBy(x: pointsPerPixel, y: pointsPerPixel)
        context.clip(to: renderer.imageRect)
        renderer.draw(history.annotations + [draft].compactMap { $0 }, in: context)
        context.restoreGState()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let hadText = textField != nil
        commitText()
        window?.makeFirstResponder(self)
        guard imageFrame.contains(convert(event.locationInWindow, from: nil)) else { return }
        if tool == .text {
            // A click that finishes one label should not start the next.
            if !hadText { beginText(at: imagePoint(event)) }
        } else {
            dragStart = imagePoint(event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        draft = annotation(from: start, to: imagePoint(event))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else { return }
        dragStart = nil
        draft = nil
        let end = imagePoint(event)
        // A plain click draws nothing.
        if hypot(end.x - start.x, end.y - start.y) * pointsPerPixel >= 4,
           let annotation = annotation(from: start, to: end) {
            add(annotation)
        }
        needsDisplay = true
    }

    private func annotation(from start: CGPoint, to end: CGPoint) -> Annotation? {
        let rect = Geometry.rect(from: start, to: end)
        switch tool {
        case .arrow: return Annotation(shape: .arrow(from: start, to: end), color: color)
        case .box: return Annotation(shape: .box(rect), color: color)
        case .mosaic: return Annotation(shape: .mosaic(rect), color: color)
        case .text: return nil
        }
    }

    private func add(_ annotation: Annotation) {
        history.add(annotation)
        onChange?()
        needsDisplay = true
    }

    // MARK: Text

    private func beginText(at point: CGPoint) {
        textTopLeft = point
        let size = max(renderer.fontSize * pointsPerPixel, 11)
        let height = ceil(size * 1.5)
        let origin = CGPoint(
            x: imageFrame.minX + point.x * pointsPerPixel - 2,
            y: imageFrame.minY + point.y * pointsPerPixel - height
        )
        let field = NSTextField(frame: NSRect(
            x: origin.x,
            y: origin.y,
            width: max(bounds.maxX - origin.x, 120),
            height: height
        ))
        field.font = .systemFont(ofSize: size, weight: .bold)
        field.textColor = NSColor(cgColor: color.cgColor)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.placeholderString = "文字を入力"
        field.delegate = self
        addSubview(field)
        textField = field
        window?.makeFirstResponder(field)
    }

    /// Turns the text being typed, if any, into an annotation.
    func commitText() {
        guard let field = textField else { return }
        // Includes text still being composed by an input method.
        let string = (field.currentEditor()?.string ?? field.stringValue)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        removeTextField()
        if !string.isEmpty {
            add(Annotation(shape: .text(string, topLeft: textTopLeft), color: color))
        }
    }

    private func removeTextField() {
        guard let field = textField else { return }
        textField = nil
        let wasEditing = field.currentEditor() != nil
        field.delegate = nil
        field.removeFromSuperview()
        if wasEditing { window?.makeFirstResponder(self) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(insertNewline(_:)):
            commitText()
            return true
        case #selector(cancelOperation(_:)):
            removeTextField()
            return true
        default:
            return false
        }
    }

    // MARK: Commands

    override func keyDown(with event: NSEvent) {
        let typed = event.charactersIgnoringModifiers?.lowercased()
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           let tool = EditorTool.allCases.first(where: { $0.key == typed }) {
            self.tool = tool
            onToolKey?(tool)
        } else {
            super.keyDown(with: event)
        }
    }

    @objc func undo(_ sender: Any?) {
        commitText()
        history.undo()
        onChange?()
        needsDisplay = true
    }

    @objc func redo(_ sender: Any?) {
        commitText()
        history.redo()
        onChange?()
        needsDisplay = true
    }

    @objc func copy(_ sender: Any?) { onCopy?() }
    @objc func saveImage(_ sender: Any?) { onSave?() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)): return history.canUndo
        case #selector(redo(_:)): return history.canRedo
        default: return true
        }
    }
}
