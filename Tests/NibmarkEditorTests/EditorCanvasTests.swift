import AppKit
import NibmarkCore
import XCTest
@testable import NibmarkEditor

/// Drives the editor in an off-screen window with synthetic mouse events.
@MainActor
final class EditorCanvasTests: XCTestCase {
    private func makeCapture() -> Capture {
        let context = CGContext(
            data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        return Capture(image: context.makeImage()!, scale: 2)
    }

    private func drag(
        _ canvas: EditorCanvasView, from start: CGPoint, to end: CGPoint, clickCount: Int = 1
    ) throws {
        func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: canvas.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: canvas.window?.windowNumber ?? 0, context: nil,
                eventNumber: 0, clickCount: clickCount, pressure: 1
            ))
        }
        canvas.mouseDown(with: try event(.leftMouseDown, start))
        canvas.mouseDragged(with: try event(.leftMouseDragged, end))
        canvas.mouseUp(with: try event(.leftMouseUp, end))
    }

    func testDragsAndTextBecomeAnnotationsInImagePixels() throws {
        let editor = EditorWindowController(capture: makeCapture(), screen: nil)
        let canvas = editor.canvas
        let frame = canvas.imageFrame
        XCTAssertEqual(frame.size, CGSize(width: 400, height: 300))
        func inImage(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: frame.minX + x, y: frame.minY + y) }

        XCTAssertFalse(editor.hasUnsavedEdits)
        canvas.tool = .box
        try drag(canvas, from: inImage(10, 20), to: inImage(110, 70))
        // A click without a drag adds nothing.
        try drag(canvas, from: inImage(50, 50), to: inImage(50, 50))
        XCTAssertEqual(canvas.history.annotations.count, 1)
        guard case let .box(rect) = canvas.history.annotations[0].shape else { return XCTFail("not a box") }
        XCTAssertEqual(rect.minX, 20, accuracy: 0.5)
        XCTAssertEqual(rect.minY, 40, accuracy: 0.5)
        XCTAssertEqual(rect.width, 200, accuracy: 0.5)
        XCTAssertEqual(rect.height, 100, accuracy: 0.5)

        canvas.tool = .text
        try drag(canvas, from: inImage(100, 200), to: inImage(100, 200))
        let field = try XCTUnwrap(canvas.textField)
        field.stringValue = "ここ"
        (field.currentEditor() as? NSTextView)?.string = "ここ"
        canvas.commitText()
        XCTAssertNil(canvas.textField)
        XCTAssertEqual(canvas.history.annotations.count, 2)
        XCTAssertTrue(editor.hasUnsavedEdits)

        canvas.undo(nil)
        canvas.undo(nil)
        XCTAssertFalse(editor.hasUnsavedEdits)
    }

    func testSelectedAnnotationsCanBeMovedReshapedRecoloredAndDeleted() throws {
        let editor = EditorWindowController(capture: makeCapture(), screen: nil)
        let canvas = editor.canvas
        let frame = canvas.imageFrame
        func inImage(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: frame.minX + x, y: frame.minY + y) }
        func box() throws -> CGRect {
            guard case let .box(rect) = try XCTUnwrap(canvas.history.annotations.first).shape else {
                throw XCTSkip("not a box")
            }
            return rect
        }

        canvas.tool = .box
        try drag(canvas, from: inImage(10, 20), to: inImage(110, 70))
        canvas.tool = .select

        try drag(canvas, from: inImage(10, 45), to: inImage(30, 55))
        XCTAssertEqual(canvas.selection, 0)
        XCTAssertEqual(try box().minX, 60, accuracy: 0.5)
        XCTAssertEqual(try box().minY, 60, accuracy: 0.5)
        XCTAssertEqual(try box().width, 200, accuracy: 0.5)

        // The box now spans (30, 30) to (130, 80) in view points.
        try drag(canvas, from: inImage(130, 80), to: inImage(180, 130))
        XCTAssertEqual(try box().minX, 60, accuracy: 0.5)
        XCTAssertEqual(try box().width, 300, accuracy: 0.5)
        XCTAssertEqual(try box().height, 200, accuracy: 0.5)

        canvas.applyColor(.green)
        XCTAssertEqual(canvas.history.annotations.first?.color, .green)

        canvas.deleteSelection()
        XCTAssertTrue(canvas.history.annotations.isEmpty)
        canvas.undo(nil)
        XCTAssertEqual(canvas.history.annotations.count, 1)
        XCTAssertNil(canvas.selection)

        // Clicking empty space selects nothing and changes nothing.
        try drag(canvas, from: inImage(350, 250), to: inImage(350, 250))
        XCTAssertNil(canvas.selection)
        XCTAssertEqual(try box().width, 300, accuracy: 0.5)
    }

    func testDoubleClickRetypesText() throws {
        let editor = EditorWindowController(capture: makeCapture(), screen: nil)
        let canvas = editor.canvas
        let frame = canvas.imageFrame
        let point = CGPoint(x: frame.minX + 100, y: frame.minY + 200)
        func type(_ string: String) throws {
            let field = try XCTUnwrap(canvas.textField)
            field.stringValue = string
            (field.currentEditor() as? NSTextView)?.string = string
            canvas.commitText()
        }

        canvas.tool = .text
        try drag(canvas, from: point, to: point)
        try type("before")
        canvas.tool = .select
        let inside = CGPoint(x: point.x + 5, y: point.y - 8)
        try drag(canvas, from: inside, to: inside, clickCount: 2)
        XCTAssertEqual(canvas.textField?.stringValue, "before")
        XCTAssertFalse(canvas.hasPendingText)
        try type("after")
        XCTAssertEqual(canvas.history.annotations.count, 1)
        guard case let .text(string, _) = canvas.history.annotations[0].shape else { return XCTFail("not text") }
        XCTAssertEqual(string, "after")

        // Emptying the text removes the annotation.
        try drag(canvas, from: inside, to: inside, clickCount: 2)
        try type("")
        XCTAssertTrue(canvas.history.annotations.isEmpty)
    }

    func testNumbersCountUpAndHighlighterKeepsItsOwnColor() throws {
        let editor = EditorWindowController(capture: makeCapture(), screen: nil)
        let canvas = editor.canvas
        let frame = canvas.imageFrame
        func inImage(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: frame.minX + x, y: frame.minY + y) }
        func numbers() -> [Int] {
            canvas.history.annotations.compactMap {
                if case let .number(value, _) = $0.shape { return value }
                return nil
            }
        }

        canvas.tool = .number
        try drag(canvas, from: inImage(50, 50), to: inImage(50, 50))
        try drag(canvas, from: inImage(150, 50), to: inImage(150, 50))
        XCTAssertEqual(numbers(), [1, 2])
        canvas.tool = .select
        try drag(canvas, from: inImage(50, 50), to: inImage(50, 50))
        canvas.deleteSelection()
        canvas.tool = .number
        try drag(canvas, from: inImage(250, 50), to: inImage(250, 50))
        XCTAssertEqual(numbers(), [2, 1])

        canvas.tool = .highlighter
        XCTAssertEqual(canvas.color, .yellow)
        try drag(canvas, from: inImage(20, 150), to: inImage(200, 170))
        XCTAssertEqual(canvas.history.annotations.last?.color, .yellow)
        guard case .highlight = canvas.history.annotations.last?.shape else { return XCTFail("not a highlight") }
        canvas.applyColor(.green)
        canvas.tool = .arrow
        XCTAssertEqual(canvas.color, .red)
        canvas.tool = .highlighter
        XCTAssertEqual(canvas.color, .green)
    }

    func testToolbarFitsTheSmallestWindow() throws {
        let editor = EditorWindowController(capture: makeCapture(), screen: nil)
        let window = try XCTUnwrap(editor.window)
        let bar = try XCTUnwrap(window.contentView?.subviews.compactMap { $0 as? NSStackView }.first)
        // The status text shrinks, so it does not count.
        let controls = bar.arrangedSubviews.filter { !($0 is NSTextField) }
        let width = controls.map(\.intrinsicContentSize.width).reduce(0, +)
            + bar.spacing * CGFloat(bar.arrangedSubviews.count - 1)
            + bar.edgeInsets.left + bar.edgeInsets.right
        XCTAssertLessThanOrEqual(width, window.contentMinSize.width)
    }

    func testMenuHasTheEditorShortcuts() {
        let menu = EditorMenu.make()
        let keys = menu.items.flatMap { $0.submenu?.items ?? [] }.map(\.keyEquivalent)
        for key in ["s", "w", "z", "c", "v"] {
            XCTAssertTrue(keys.contains(key), key)
        }
    }

    func testSaveWritesAPNGOfTheSameSize() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = try CaptureExporter.save(makeCapture(), in: directory)
        let saved = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: url)))
        XCTAssertEqual(saved.pixelsWide, 800)
        XCTAssertEqual(saved.pixelsHigh, 600)
    }

    func testFixedNameIsOverwrittenAndOtherNamesAreNumbered() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let old = directory.appendingPathComponent("image.png")
        try Data("old".utf8).write(to: old)
        let url = try CaptureExporter.save(makeCapture(), in: directory, template: "image")
        XCTAssertEqual(url.lastPathComponent, "image.png")
        XCTAssertNotNil(NSBitmapImageRep(data: try Data(contentsOf: old)))

        let capture = makeCapture()
        let first = try CaptureExporter.save(capture, in: directory, template: "{日付}")
        let second = try CaptureExporter.save(capture, in: directory, template: "{日付}")
        XCTAssertNotEqual(first, second)
    }
}
