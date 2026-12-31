import CoreGraphics
import CoreText
import Foundation

/// Draws a captured image with its annotations, both on screen and for export,
/// so what is shown is what gets copied or saved.
public final class AnnotationRenderer {
    public let capture: Capture

    private var didPixelate = false
    private var pixelatedImage: CGImage?

    public init(capture: Capture) {
        self.capture = capture
    }

    public var imageRect: CGRect {
        CGRect(x: 0, y: 0, width: capture.image.width, height: capture.image.height)
    }

    public var lineWidth: CGFloat { 4 * capture.scale }
    public var fontSize: CGFloat { 20 * capture.scale }
    /// Larger than the capture's ordinary text, so letters do not survive.
    public var mosaicBlockSize: Int { max(8, Int(14 * capture.scale)) }

    /// Draws into a context whose user space is image pixels.
    public func draw(_ annotations: [Annotation], in context: CGContext) {
        context.draw(capture.image, in: imageRect)

        // Mosaics go first, so arrows and labels on top of them stay sharp.
        for case let .mosaic(rect) in annotations.map(\.shape) {
            drawMosaic(rect, in: context)
        }
        for annotation in annotations {
            context.saveGState()
            switch annotation.shape {
            case let .arrow(start, end):
                let points = ArrowGeometry.outline(from: start, to: end, lineWidth: lineWidth)
                if !points.isEmpty {
                    context.addLines(between: points)
                    context.closePath()
                    context.setFillColor(annotation.color.cgColor)
                    context.fillPath()
                }
            case let .box(rect):
                context.setStrokeColor(annotation.color.cgColor)
                context.setLineWidth(lineWidth)
                context.setLineJoin(.round)
                context.stroke(rect)
            case let .text(string, topLeft):
                drawText(string, at: topLeft, color: annotation.color, in: context)
            case .mosaic:
                break
            }
            context.restoreGState()
        }
    }

    /// The annotated image at the capture's own size. Nil if it cannot be made;
    /// callers must not fall back to the image without annotations.
    public func render(_ annotations: [Annotation]) -> Capture? {
        if annotations.contains(where: { if case .mosaic = $0.shape { return true } else { return false } }),
           pixelated() == nil {
            return nil
        }
        let space = capture.image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        guard
            let context = Self.bitmap(
                width: capture.image.width,
                height: capture.image.height,
                space: space
            )
        else { return nil }
        draw(annotations, in: context)
        guard let image = context.makeImage() else { return nil }
        return Capture(image: image, scale: capture.scale)
    }

    private static func bitmap(width: Int, height: Int, space: CGColorSpace?) -> CGContext? {
        func make(_ space: CGColorSpace) -> CGContext? {
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        // Some display color spaces cannot back a bitmap context.
        if let space, let context = make(space) { return context }
        return CGColorSpace(name: CGColorSpace.sRGB).flatMap(make)
    }

    private func drawMosaic(_ rect: CGRect, in context: CGContext) {
        let area = rect.integral.intersection(imageRect)
        guard !area.isNull, !area.isEmpty else { return }
        context.saveGState()
        context.clip(to: area)
        if let image = pixelated() {
            context.interpolationQuality = .none
            context.draw(image, in: imageRect)
        } else {
            // Never leave the area readable.
            context.setFillColor(AnnotationColor.black.cgColor)
            context.fill(area)
        }
        context.restoreGState()
    }

    /// The whole image with every block replaced by its average color.
    private func pixelated() -> CGImage? {
        if didPixelate { return pixelatedImage }
        didPixelate = true

        let width = capture.image.width
        let height = capture.image.height
        let space = capture.image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        guard let context = Self.bitmap(width: width, height: height, space: space) else { return nil }
        context.draw(capture.image, in: imageRect)
        guard let data = context.data else { return nil }

        let rowBytes = context.bytesPerRow
        let pixels = data.bindMemory(to: UInt8.self, capacity: rowBytes * height)
        let block = mosaicBlockSize
        for top in stride(from: 0, to: height, by: block) {
            let rows = top..<min(top + block, height)
            for left in stride(from: 0, to: width, by: block) {
                let columns = left..<min(left + block, width)
                var sum = (0, 0, 0, 0)
                for y in rows {
                    for x in columns {
                        let i = y * rowBytes + x * 4
                        sum.0 += Int(pixels[i])
                        sum.1 += Int(pixels[i + 1])
                        sum.2 += Int(pixels[i + 2])
                        sum.3 += Int(pixels[i + 3])
                    }
                }
                let count = rows.count * columns.count
                let average = (
                    UInt8(sum.0 / count), UInt8(sum.1 / count), UInt8(sum.2 / count), UInt8(sum.3 / count)
                )
                for y in rows {
                    for x in columns {
                        let i = y * rowBytes + x * 4
                        (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = average
                    }
                }
            }
        }
        pixelatedImage = context.makeImage()
        return pixelatedImage
    }

    /// The area covered by a line of text whose top left is `topLeft`.
    public func textBounds(_ string: String, topLeft: CGPoint) -> CGRect {
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CTLineGetTypographicBounds(makeLine(string), &ascent, &descent, nil)
        return CGRect(x: topLeft.x, y: topLeft.y - ascent - descent, width: width, height: ascent + descent)
    }

    private var font: CTFont {
        CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, "ja" as CFString)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
    }

    /// A line that takes its color from the context it is drawn into.
    private func makeLine(_ string: String) -> CTLine {
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorFromContextAttributeName: true,
        ]
        let text = CFAttributedStringCreate(nil, string as CFString, attributes as CFDictionary)!
        return CTLineCreateWithAttributedString(text)
    }

    private func drawText(_ string: String, at topLeft: CGPoint, color: AnnotationColor, in context: CGContext) {
        let baseline = CGPoint(x: topLeft.x, y: topLeft.y - CTFontGetAscent(font))
        let line = makeLine(string)

        context.textMatrix = .identity
        // The outline is stroked first and the letters filled over its inner half.
        context.setLineJoin(.round)
        context.setLineWidth(fontSize * 0.18)
        context.setStrokeColor(color.outlineColor)
        context.setTextDrawingMode(.stroke)
        context.textPosition = baseline
        CTLineDraw(line, context)

        context.setFillColor(color.cgColor)
        context.setTextDrawingMode(.fill)
        context.textPosition = baseline
        CTLineDraw(line, context)
    }
}
