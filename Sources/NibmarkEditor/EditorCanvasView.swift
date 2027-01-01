import AppKit
import NibmarkCore

enum EditorTool: Int, CaseIterable {
    case select, arrow, box, text, mosaic, number, highlighter

    var title: String {
        switch self {
        case .select: return "選択 (V)"
        case .arrow: return "矢印 (A)"
        case .box: return "枠 (R)"
        case .text: return "文字 (T)"
        case .mosaic: return "ぼかし (B)"
        case .number: return "番号 (N)"
        case .highlighter: return "蛍光ペン (H)"
        }
    }

    var key: String {
        switch self {
        case .select: return "v"
        case .arrow: return "a"
        case .box: return "r"
        case .text: return "t"
        case .mosaic: return "b"
        case .number: return "n"
        case .highlighter: return "h"
        }
    }
}

/// Shows the image scaled to fit and turns mouse input into annotations.
/// With the select tool, placed annotations can be moved, reshaped, recolored,
/// retyped and deleted.
final class EditorCanvasView: NSView, NSTextFieldDelegate, NSMenuItemValidation {
    let renderer: AnnotationRenderer
    private(set) var history = AnnotationHistory()
    /// The highlighter keeps its own color, which starts as yellow.
    private var penColor = AnnotationColor.red
    private var highlighterColor = AnnotationColor.yellow
    /// The color the next annotation gets with the current tool.
    var color: AnnotationColor {
        get { tool == .highlighter ? highlighterColor : penColor }
        set {
            if tool == .highlighter { highlighterColor = newValue } else { penColor = newValue }
            textField?.textColor = NSColor(cgColor: newValue.cgColor)
        }
    }
    var tool = EditorTool.arrow {
        didSet {
            commitText()
            if tool != .select { selection = nil }
            onColorPicked?(color)
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    var onChange: (() -> Void)?
    var onToolKey: ((EditorTool) -> Void)?
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    /// The color control should show this color, taken from a selection.
    var onColorPicked: ((AnnotationColor) -> Void)?

    /// Index of the selected annotation.
    private(set) var selection: Int?
    /// A move or reshape in progress, not yet in the history.
    private var drag: Drag?
    /// Index of the text annotation being retyped.
    private var editingIndex: Int?

    private struct Drag {
        let index: Int
        let original: Annotation
        let start: CGPoint
        /// Nil moves the whole annotation.
        let handle: AnnotationHandle?
        var result: Annotation
        var didMove = false
    }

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
        let cursor: NSCursor
        switch tool {
        case .select: cursor = .arrow
        case .text: cursor = .iBeam
        case .arrow, .box, .mosaic, .number, .highlighter: cursor = .crosshair
        }
        addCursorRect(imageFrame, cursor: cursor)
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
        renderer.draw(shownAnnotations, in: context)
        context.restoreGState()
        drawSelection()
    }

    /// The history with whatever is being dragged or retyped applied to it.
    private var shownAnnotations: [Annotation] {
        var shown = history.annotations
        if let drag { shown[drag.index] = drag.result }
        if let editingIndex { shown.remove(at: editingIndex) }
        if let draft { shown.append(draft) }
        return shown
    }

    private var selectedAnnotation: Annotation? {
        if let drag { return drag.result }
        guard let selection, history.annotations.indices.contains(selection) else { return nil }
        return history.annotations[selection]
    }

    private func viewPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: imageFrame.minX + point.x * pointsPerPixel,
            y: imageFrame.minY + point.y * pointsPerPixel
        )
    }

    /// Handles and outlines are only for the screen; they are never exported.
    private func drawSelection() {
        guard editingIndex == nil, let annotation = selectedAnnotation else { return }
        if annotation.handles.isEmpty {
            let bounds = renderer.bounds(of: annotation)
            let origin = viewPoint(bounds.origin)
            let outline = NSBezierPath(rect: NSRect(
                x: origin.x,
                y: origin.y,
                width: bounds.width * pointsPerPixel,
                height: bounds.height * pointsPerPixel
            ).insetBy(dx: -4, dy: -4))
            outline.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            outline.stroke()
        }
        for (_, point) in annotation.handles {
            let center = viewPoint(point)
            let knob = NSBezierPath(ovalIn: NSRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
            NSColor.white.setFill()
            knob.fill()
            NSColor.controlAccentColor.setStroke()
            knob.lineWidth = 2
            knob.stroke()
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let hadText = textField != nil
        commitText()
        window?.makeFirstResponder(self)
        guard imageFrame.contains(convert(event.locationInWindow, from: nil)) else {
            select(nil)
            return
        }
        if tool == .select {
            beginSelectDrag(at: imagePoint(event), clickCount: event.clickCount)
        } else if tool == .text {
            // A click that finishes one label should not start the next.
            if !hadText { beginText(at: imagePoint(event)) }
        } else if tool == .number {
            // Shown at once; dragging adjusts where it lands.
            dragStart = imagePoint(event)
            draft = numberMarker(at: imagePoint(event))
            needsDisplay = true
        } else {
            dragStart = imagePoint(event)
        }
    }

    private func beginSelectDrag(at point: CGPoint, clickCount: Int) {
        let reach = 8 / pointsPerPixel
        // A handle of the current selection wins over whatever is under it.
        if let selection, let annotation = selectedAnnotation,
           let grabbed = annotation.handles.first(where: {
               hypot($0.point.x - point.x, $0.point.y - point.y) <= reach
           }) {
            drag = Drag(index: selection, original: annotation, start: point, handle: grabbed.handle, result: annotation)
            return
        }
        guard let index = renderer.hitTest(point, in: history.annotations, tolerance: 6 / pointsPerPixel) else {
            select(nil)
            return
        }
        select(index)
        let annotation = history.annotations[index]
        if clickCount == 2, case let .text(string, topLeft) = annotation.shape {
            editingIndex = index
            beginText(at: topLeft, string: string)
        } else {
            drag = Drag(index: index, original: annotation, start: point, handle: nil, result: annotation)
        }
    }

    private func select(_ index: Int?) {
        selection = index
        if let annotation = selectedAnnotation, annotation.isColored {
            remember(annotation.color, for: annotation)
            onColorPicked?(annotation.color)
        }
        needsDisplay = true
    }

    /// Makes `newColor` the one used next for annotations of this kind.
    private func remember(_ newColor: AnnotationColor, for annotation: Annotation) {
        if case .highlight = annotation.shape {
            highlighterColor = newColor
        } else {
            penColor = newColor
        }
    }

    private func numberMarker(at point: CGPoint) -> Annotation {
        Annotation(shape: .number(history.nextNumber, center: point), color: color)
    }

    private func updateDrag(to point: CGPoint) {
        guard var drag else { return }
        let dx = point.x - drag.start.x
        let dy = point.y - drag.start.y
        // A click that wobbles must not nudge the annotation.
        drag.didMove = drag.didMove || hypot(dx, dy) * pointsPerPixel >= 3
        guard drag.didMove else { return self.drag = drag }
        if let handle = drag.handle {
            drag.result = drag.original.moving(handle, to: point)
        } else {
            // Keep the middle on the image so it cannot be lost off the edge.
            let bounds = renderer.bounds(of: drag.original)
            let image = renderer.imageRect
            drag.result = drag.original.offsetBy(
                dx: min(max(dx, image.minX - bounds.midX), image.maxX - bounds.midX),
                dy: min(max(dy, image.minY - bounds.midY), image.maxY - bounds.midY)
            )
        }
        self.drag = drag
        needsDisplay = true
    }

    private func endDrag() {
        guard let finished = drag else { return }
        drag = nil
        // A reshape that collapses the annotation is dropped.
        let bounds = renderer.bounds(of: finished.result)
        if finished.didMove, max(bounds.width, bounds.height) * pointsPerPixel >= 4 {
            history.replace(at: finished.index, with: finished.result)
            onChange?()
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if drag != nil { return updateDrag(to: imagePoint(event)) }
        guard let start = dragStart else { return }
        draft = tool == .number
            ? numberMarker(at: imagePoint(event))
            : annotation(from: start, to: imagePoint(event))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if drag != nil {
            updateDrag(to: imagePoint(event))
            return endDrag()
        }
        guard let start = dragStart else { return }
        dragStart = nil
        draft = nil
        let end = imagePoint(event)
        if tool == .number {
            add(numberMarker(at: end))
        } else if hypot(end.x - start.x, end.y - start.y) * pointsPerPixel >= 4, // A plain click draws nothing.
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
        case .highlighter: return Annotation(shape: .highlight(rect), color: color)
        case .select, .text, .number: return nil
        }
    }

    private func add(_ annotation: Annotation) {
        history.add(annotation)
        onChange?()
        needsDisplay = true
    }

    // MARK: Changing the selection

    /// Sets the color for new annotations and for the selected one.
    func applyColor(_ newColor: AnnotationColor) {
        guard textField == nil, let selection, var annotation = selectedAnnotation, annotation.isColored else {
            color = newColor
            return
        }
        remember(newColor, for: annotation)
        annotation.color = newColor
        history.replace(at: selection, with: annotation)
        onChange?()
        needsDisplay = true
    }

    func deleteSelection() {
        guard let selection else { return }
        drag = nil
        self.selection = nil
        history.remove(at: selection)
        onChange?()
        needsDisplay = true
    }

    // MARK: Text

    private func beginText(at point: CGPoint, string: String = "") {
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
        field.stringValue = string
        field.delegate = self
        addSubview(field)
        textField = field
        window?.makeFirstResponder(field)
        needsDisplay = true
    }

    /// Whether what is being typed differs from what is already placed.
    var hasPendingText: Bool {
        guard let field = textField else { return false }
        let typed = field.currentEditor()?.string ?? field.stringValue
        if let editingIndex, case let .text(string, _) = history.annotations[editingIndex].shape {
            return typed != string
        }
        return !typed.isEmpty
    }

    /// Turns the text being typed, if any, into an annotation.
    func commitText() {
        guard let field = textField else { return }
        // Includes text still being composed by an input method.
        let string = (field.currentEditor()?.string ?? field.stringValue)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let index = editingIndex
        // The tool may already have changed, so not `color`.
        let color = penColor
        removeTextField()
        if let index {
            guard case let .text(_, topLeft) = history.annotations[index].shape else { return }
            if string.isEmpty {
                selection = nil
                history.remove(at: index)
            } else {
                history.replace(at: index, with: Annotation(shape: .text(string, topLeft: topLeft), color: color))
            }
            onChange?()
            needsDisplay = true
        } else if !string.isEmpty {
            add(Annotation(shape: .text(string, topLeft: textTopLeft), color: color))
        }
    }

    private func removeTextField() {
        guard let field = textField else { return }
        textField = nil
        editingIndex = nil
        needsDisplay = true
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
        // Delete and forward delete.
        if event.keyCode == 51 || event.keyCode == 117 {
            return deleteSelection()
        }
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
        // Indices may mean something else after stepping through the history.
        selection = nil
        drag = nil
        history.undo()
        onChange?()
        needsDisplay = true
    }

    @objc func redo(_ sender: Any?) {
        commitText()
        selection = nil
        drag = nil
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
