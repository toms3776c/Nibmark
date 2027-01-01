import CoreGraphics
import Foundation

/// Annotation coordinates are image pixels with a bottom-left origin, so they
/// do not depend on how large the image is shown.
public struct Annotation: Equatable {
    public enum Shape: Equatable {
        case arrow(from: CGPoint, to: CGPoint)
        case box(CGRect)
        /// `topLeft` is where the first line starts.
        case text(String, topLeft: CGPoint)
        case mosaic(CGRect)
        /// A step number in a filled circle.
        case number(Int, center: CGPoint)
        /// A see-through marker over an area, such as a line of text.
        case highlight(CGRect)
    }

    public var shape: Shape
    public var color: AnnotationColor

    public init(shape: Shape, color: AnnotationColor) {
        self.shape = shape
        self.color = color
    }

    /// Mosaics show the image itself, so their color means nothing.
    public var isColored: Bool {
        if case .mosaic = shape { return false }
        return true
    }
}

public enum AnnotationColor: Int, CaseIterable {
    case red, yellow, green, blue, black, white

    public var cgColor: CGColor {
        let (r, g, b): (CGFloat, CGFloat, CGFloat)
        switch self {
        case .red: (r, g, b) = (1.0, 0.23, 0.19)
        case .yellow: (r, g, b) = (1.0, 0.8, 0.0)
        case .green: (r, g, b) = (0.2, 0.78, 0.35)
        case .blue: (r, g, b) = (0.0, 0.48, 1.0)
        case .black: (r, g, b) = (0.0, 0.0, 0.0)
        case .white: (r, g, b) = (1.0, 1.0, 1.0)
        }
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// Readable around text of this color.
    public var outlineColor: CGColor {
        switch self {
        case .white, .yellow: return AnnotationColor.black.cgColor
        default: return AnnotationColor.white.cgColor
        }
    }
}

/// The annotations on one image, back to front, with undo and redo.
public struct AnnotationHistory {
    public private(set) var annotations: [Annotation] = []
    private var past: [[Annotation]] = []
    private var future: [[Annotation]] = []

    public init() {}

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// The smallest step number not on the image, so deleting a marker and
    /// placing another fills the gap.
    public var nextNumber: Int {
        let used = Set(annotations.compactMap { annotation -> Int? in
            if case let .number(value, _) = annotation.shape { return value }
            return nil
        })
        var next = 1
        while used.contains(next) { next += 1 }
        return next
    }

    public mutating func add(_ annotation: Annotation) {
        change { $0.append(annotation) }
    }

    public mutating func replace(at index: Int, with annotation: Annotation) {
        guard annotations.indices.contains(index), annotations[index] != annotation else { return }
        change { $0[index] = annotation }
    }

    public mutating func remove(at index: Int) {
        guard annotations.indices.contains(index) else { return }
        change { $0.remove(at: index) }
    }

    public mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(annotations)
        annotations = previous
    }

    public mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(annotations)
        annotations = next
    }

    private mutating func change(_ apply: (inout [Annotation]) -> Void) {
        past.append(annotations)
        future = []
        apply(&annotations)
    }
}

public enum ArrowGeometry {
    /// The outline of an arrow with a tapered shaft, pointing at `end`.
    /// Empty when the arrow is too short to have a direction.
    public static func outline(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat) -> [CGPoint] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length >= 1 else { return [] }
        let along = CGVector(dx: dx / length, dy: dy / length)
        let across = CGVector(dx: -along.dy, dy: along.dx)
        let headLength = min(lineWidth * 4.5, length * 0.6)
        let headHalf = headLength * 0.6
        let neckHalf = min(lineWidth * 0.8, headHalf * 0.5)
        let neck = CGPoint(x: end.x - along.dx * headLength, y: end.y - along.dy * headLength)

        func offset(_ point: CGPoint, _ distance: CGFloat) -> CGPoint {
            CGPoint(x: point.x + across.dx * distance, y: point.y + across.dy * distance)
        }
        return [
            offset(start, lineWidth * 0.2),
            offset(neck, neckHalf),
            offset(neck, headHalf),
            end,
            offset(neck, -headHalf),
            offset(neck, -neckHalf),
            offset(start, -lineWidth * 0.2),
        ]
    }
}
