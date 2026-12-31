import CoreGraphics
import Foundation

/// Coordinate math shared by the capture overlay.
///
/// AppKit uses a bottom-left origin, while CoreGraphics window bounds and
/// images use a top-left origin.
public enum Geometry {
    /// The rectangle spanned by a drag, whatever its direction.
    public static func rect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    /// How far `point` is from the line segment between `start` and `end`.
    public static func distance(from point: CGPoint, toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        var along: CGFloat = 0
        if lengthSquared > 0 {
            along = min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared, 0), 1)
        }
        return hypot(point.x - (start.x + along * dx), point.y - (start.y + along * dy))
    }

    /// Converts a selection inside a view (points, bottom-left origin) to the
    /// pixel rectangle of an image that fills that view (top-left origin).
    public static func pixelCropRect(
        selection: CGRect,
        viewSize: CGSize,
        imageSize: CGSize
    ) -> CGRect {
        guard viewSize.width > 0, viewSize.height > 0 else { return .zero }
        let scaleX = imageSize.width / viewSize.width
        let scaleY = imageSize.height / viewSize.height
        let flipped = CGRect(
            x: selection.minX * scaleX,
            y: (viewSize.height - selection.maxY) * scaleY,
            width: selection.width * scaleX,
            height: selection.height * scaleY
        )
        let bounds = CGRect(origin: .zero, size: imageSize)
        let clipped = flipped.integral.intersection(bounds)
        return clipped.isNull ? .zero : clipped
    }

    /// Converts a global CoreGraphics rectangle to global AppKit coordinates.
    /// `primaryHeight` is the height of the screen that holds the menu bar.
    public static func appKitRect(fromCoreGraphics rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
