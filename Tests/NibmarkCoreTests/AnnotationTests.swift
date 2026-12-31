import CoreGraphics
import XCTest
@testable import NibmarkCore

/// Alternating one-pixel black and white columns.
private func stripes(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    for x in 0..<width {
        context.setFillColor(gray: x.isMultiple(of: 2) ? 0 : 1, alpha: 1)
        context.fill(CGRect(x: x, y: 0, width: 1, height: height))
    }
    return context.makeImage()!
}

/// RGB at a pixel, counted from the bottom left.
private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (Int, Int, Int) {
    let context = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: -x, y: -y, width: image.width, height: image.height))
    let data = context.data!.bindMemory(to: UInt8.self, capacity: 4)
    return (Int(data[0]), Int(data[1]), Int(data[2]))
}

final class AnnotationRendererTests: XCTestCase {
    private let renderer = AnnotationRenderer(capture: Capture(image: stripes(width: 200, height: 100), scale: 1))

    func testMosaicHidesDetailOnlyInsideItsRect() throws {
        let rect = CGRect(x: 28, y: 14, width: 84, height: 56)
        let image = try XCTUnwrap(renderer.render([Annotation(shape: .mosaic(rect), color: .red)])).image

        XCTAssertEqual(image.width, 200)
        XCTAssertEqual(image.height, 100)
        for x in [28, 29, 70, 111] {
            XCTAssertEqual(pixel(image, x, 40).0, 127, accuracy: 3, "x=\(x)")
        }
        XCTAssertEqual(pixel(image, 26, 40).0, 0, accuracy: 3)
        XCTAssertEqual(pixel(image, 113, 40).0, 255, accuracy: 3)
        XCTAssertEqual(pixel(image, 70, 80).0, 0, accuracy: 3)
        XCTAssertEqual(pixel(image, 70, 12).0, 0, accuracy: 3)
    }

    func testBoxAndArrowUseTheirColor() throws {
        let image = try XCTUnwrap(renderer.render([
            Annotation(shape: .box(CGRect(x: 20, y: 20, width: 60, height: 60)), color: .blue),
            Annotation(shape: .arrow(from: CGPoint(x: 100, y: 50), to: CGPoint(x: 190, y: 50)), color: .black),
        ])).image

        XCTAssertGreaterThan(pixel(image, 21, 50).2, 200)
        XCTAssertLessThan(pixel(image, 21, 50).0, 50)
        // Inside the arrow head, on a column that was white.
        XCTAssertLessThan(pixel(image, 175, 50).0, 50)
    }

    func testTextIsDrawnBelowItsTopLeft() throws {
        let image = try XCTUnwrap(renderer.render([
            Annotation(shape: .text("■■■", topLeft: CGPoint(x: 10, y: 90)), color: .red),
        ])).image

        let red = (60...89).contains { y in
            (10...80).contains { x in
                let color = pixel(image, x, y)
                return color.0 > 200 && color.1 < 100
            }
        }
        XCTAssertTrue(red)
    }
}

final class AnnotationHistoryTests: XCTestCase {
    func testUndoAndRedo() {
        let first = Annotation(shape: .box(.zero), color: .red)
        let second = Annotation(shape: .mosaic(.zero), color: .red)
        var history = AnnotationHistory()
        history.add(first)
        history.add(second)
        history.undo()
        XCTAssertEqual(history.annotations, [first])
        history.redo()
        XCTAssertEqual(history.annotations, [first, second])
        history.undo()
        history.add(first)
        XCTAssertFalse(history.canRedo)
    }

    func testArrowPointsAtItsEnd() {
        let end = CGPoint(x: 100, y: 0)
        let outline = ArrowGeometry.outline(from: .zero, to: end, lineWidth: 4)
        XCTAssertEqual(outline.map(\.x).max(), 100)
        XCTAssertTrue(outline.contains(end))
        XCTAssertTrue(ArrowGeometry.outline(from: .zero, to: .zero, lineWidth: 4).isEmpty)
    }
}
