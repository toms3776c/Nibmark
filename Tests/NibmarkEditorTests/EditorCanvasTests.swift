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

    private func drag(_ canvas: EditorCanvasView, from start: CGPoint, to end: CGPoint) throws {
        func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: canvas.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: canvas.window?.windowNumber ?? 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1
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
}
