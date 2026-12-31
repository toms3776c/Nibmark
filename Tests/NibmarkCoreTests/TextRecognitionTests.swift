import AppKit
import XCTest
@testable import NibmarkCore

final class TextLayoutTests: XCTestCase {
    private func fragment(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 100) -> TextFragment {
        TextFragment(text: text, box: CGRect(x: x, y: y, width: width, height: 20))
    }

    func testLinesRunTopToBottomAndLeftToRight() {
        let text = TextLayout.string(from: [
            fragment("third", x: 0, y: 0),
            fragment("second", x: 200, y: 97),
            fragment("first", x: 0, y: 100),
        ])
        XCTAssertEqual(text, "first second\nthird")
    }

    func testClosePiecesOfJapaneseAreJoinedWithoutSpace() {
        let text = TextLayout.string(from: [
            fragment("画面の", x: 0, y: 0),
            fragment("文字", x: 104, y: 0),
        ])
        XCTAssertEqual(text, "画面の文字")
    }

    func testSeparateColumnsOfJapaneseKeepASpace() {
        let text = TextLayout.string(from: [
            fragment("名前", x: 0, y: 0),
            fragment("値段", x: 300, y: 0),
        ])
        XCTAssertEqual(text, "名前 値段")
    }

    func testNoFragmentsGiveEmptyString() {
        XCTAssertEqual(TextLayout.string(from: []), "")
    }
}

/// Runs the real recognizer on text drawn into an image.
final class TextRecognizerTests: XCTestCase {
    private func image(_ lines: [String]) throws -> CGImage {
        let size = NSSize(width: 800, height: 80 * lines.count + 40)
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, line) in lines.enumerated() {
            (line as NSString).draw(
                at: NSPoint(x: 40, y: size.height - CGFloat(index + 1) * 80),
                withAttributes: [.font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black]
            )
        }
        return try XCTUnwrap(context.makeImage())
    }

    func testReadsJapaneseAndEnglishInOrder() throws {
        let text = try TextRecognizer.recognize(in: image(["今日はいい天気です", "Hello world 2026"]))
        XCTAssertEqual(text, "今日はいい天気です\nHello world 2026")
    }

    func testBlankImageHasNoText() throws {
        XCTAssertEqual(try TextRecognizer.recognize(in: image([""])), "")
    }
}
