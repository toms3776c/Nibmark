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

final class MarkerRendererTests: XCTestCase {
    private func solid(_ gray: CGFloat) -> AnnotationRenderer {
        let context = CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        return AnnotationRenderer(capture: Capture(image: context.makeImage()!, scale: 1))
    }

    private let highlight = Annotation(
        shape: .highlight(CGRect(x: 10, y: 60, width: 80, height: 20)), color: .yellow
    )

    func testHighlightTintsLightBackgrounds() throws {
        let image = try XCTUnwrap(solid(1).render([highlight])).image
        XCTAssertGreaterThan(pixel(image, 50, 70).0, 240)
        XCTAssertLessThan(pixel(image, 50, 70).2, 160)
        XCTAssertGreaterThan(pixel(image, 50, 30).2, 240)
    }

    func testHighlightShowsOnDarkBackgrounds() throws {
        let image = try XCTUnwrap(solid(0.1).render([highlight])).image
        XCTAssertGreaterThan(pixel(image, 50, 70).0, 80)
        XCTAssertLessThan(pixel(image, 50, 70).0, 160)
        XCTAssertLessThan(pixel(image, 50, 30).0, 40)
    }

    func testNumberIsAFilledCircle() throws {
        let image = try XCTUnwrap(solid(1).render([
            Annotation(shape: .number(1, center: CGPoint(x: 50, y: 50)), color: .blue),
        ])).image
        // Inside the circle, left of the digit.
        XCTAssertGreaterThan(pixel(image, 38, 50).2, 200)
        XCTAssertLessThan(pixel(image, 38, 50).0, 50)
        // The digit is white.
        XCTAssertTrue((42...58).contains { pixel(image, $0, 50).0 > 200 })
        XCTAssertGreaterThan(pixel(image, 75, 50).0, 240)
    }

    func testNextNumberFillsGaps() {
        var history = AnnotationHistory()
        XCTAssertEqual(history.nextNumber, 1)
        history.add(Annotation(shape: .number(1, center: .zero), color: .red))
        history.add(Annotation(shape: .number(2, center: .zero), color: .red))
        XCTAssertEqual(history.nextNumber, 3)
        history.remove(at: 0)
        XCTAssertEqual(history.nextNumber, 1)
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

    func testReplaceAndRemoveCanBeUndone() {
        let box = Annotation(shape: .box(CGRect(x: 0, y: 0, width: 10, height: 10)), color: .red)
        let moved = box.offsetBy(dx: 5, dy: 0)
        var history = AnnotationHistory()
        history.add(box)
        history.replace(at: 0, with: moved)
        history.remove(at: 0)
        XCTAssertTrue(history.annotations.isEmpty)
        history.undo()
        XCTAssertEqual(history.annotations, [moved])
        history.undo()
        XCTAssertEqual(history.annotations, [box])
        // Replacing with the same value is not a step.
        history.replace(at: 0, with: box)
        history.undo()
        XCTAssertTrue(history.annotations.isEmpty)
    }

    func testHandlesReshapeAroundTheOppositeEnd() {
        let box = Annotation(shape: .mosaic(CGRect(x: 10, y: 10, width: 20, height: 20)), color: .red)
        XCTAssertEqual(
            box.moving(.topRight, to: CGPoint(x: 0, y: 50)).shape,
            .mosaic(CGRect(x: 0, y: 10, width: 10, height: 40))
        )
        let arrow = Annotation(shape: .arrow(from: .zero, to: CGPoint(x: 10, y: 0)), color: .red)
        XCTAssertEqual(
            arrow.moving(.arrowStart, to: CGPoint(x: 3, y: 4)).shape,
            .arrow(from: CGPoint(x: 3, y: 4), to: CGPoint(x: 10, y: 0))
        )
    }

    func testHitTestPrefersLinesThenBoxesThenMosaics() {
        let renderer = AnnotationRenderer(capture: Capture(image: stripes(width: 200, height: 200), scale: 1))
        let annotations = [
            Annotation(shape: .arrow(from: CGPoint(x: 40, y: 100), to: CGPoint(x: 160, y: 100)), color: .red),
            Annotation(shape: .box(CGRect(x: 20, y: 20, width: 160, height: 160)), color: .red),
            Annotation(shape: .mosaic(CGRect(x: 0, y: 0, width: 200, height: 200)), color: .red),
        ]
        func hit(_ x: CGFloat, _ y: CGFloat) -> Int? {
            renderer.hitTest(CGPoint(x: x, y: y), in: annotations, tolerance: 2)
        }
        XCTAssertEqual(hit(100, 101), 0)
        XCTAssertEqual(hit(21, 60), 1)
        XCTAssertEqual(hit(100, 60), 1)
        XCTAssertEqual(hit(5, 5), 2)
    }

    func testArrowPointsAtItsEnd() {
        let end = CGPoint(x: 100, y: 0)
        let outline = ArrowGeometry.outline(from: .zero, to: end, lineWidth: 4)
        XCTAssertEqual(outline.map(\.x).max(), 100)
        XCTAssertTrue(outline.contains(end))
        XCTAssertTrue(ArrowGeometry.outline(from: .zero, to: .zero, lineWidth: 4).isEmpty)
    }
}
