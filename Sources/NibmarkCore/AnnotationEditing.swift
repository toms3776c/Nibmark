import CoreGraphics
import Foundation

/// A point that can be dragged to reshape the selected annotation.
public enum AnnotationHandle: Equatable {
    case arrowStart, arrowEnd
    case bottomLeft, bottomRight, topLeft, topRight
}

extension Annotation {
    public var handles: [(handle: AnnotationHandle, point: CGPoint)] {
        switch shape {
        case let .arrow(from, to):
            return [(.arrowStart, from), (.arrowEnd, to)]
        case let .box(rect), let .mosaic(rect):
            return [
                (.bottomLeft, CGPoint(x: rect.minX, y: rect.minY)),
                (.bottomRight, CGPoint(x: rect.maxX, y: rect.minY)),
                (.topLeft, CGPoint(x: rect.minX, y: rect.maxY)),
                (.topRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            ]
        case .text:
            return []
        }
    }

    /// The annotation with `handle` dragged to `point`; the opposite end stays.
    public func moving(_ handle: AnnotationHandle, to point: CGPoint) -> Annotation {
        var result = self
        switch shape {
        case let .arrow(from, to):
            if handle == .arrowStart {
                result.shape = .arrow(from: point, to: to)
            } else if handle == .arrowEnd {
                result.shape = .arrow(from: from, to: point)
            }
        case let .box(rect), let .mosaic(rect):
            let anchor: CGPoint
            switch handle {
            case .bottomLeft: anchor = CGPoint(x: rect.maxX, y: rect.maxY)
            case .bottomRight: anchor = CGPoint(x: rect.minX, y: rect.maxY)
            case .topLeft: anchor = CGPoint(x: rect.maxX, y: rect.minY)
            case .topRight: anchor = CGPoint(x: rect.minX, y: rect.minY)
            case .arrowStart, .arrowEnd: return self
            }
            let resized = Geometry.rect(from: anchor, to: point)
            if case .box = shape {
                result.shape = .box(resized)
            } else {
                result.shape = .mosaic(resized)
            }
        case .text:
            break
        }
        return result
    }

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> Annotation {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + dx, y: point.y + dy) }
        var result = self
        switch shape {
        case let .arrow(from, to): result.shape = .arrow(from: moved(from), to: moved(to))
        case let .box(rect): result.shape = .box(rect.offsetBy(dx: dx, dy: dy))
        case let .text(string, topLeft): result.shape = .text(string, topLeft: moved(topLeft))
        case let .mosaic(rect): result.shape = .mosaic(rect.offsetBy(dx: dx, dy: dy))
        }
        return result
    }
}

extension AnnotationRenderer {
    /// The rectangle around an annotation, ignoring line thickness.
    public func bounds(of annotation: Annotation) -> CGRect {
        switch annotation.shape {
        case let .arrow(from, to): return Geometry.rect(from: from, to: to)
        case let .box(rect), let .mosaic(rect): return rect
        case let .text(string, topLeft): return textBounds(string, topLeft: topLeft)
        }
    }

    /// The annotation a click at `point` picks. Lines and text come first, then
    /// the inside of a box, then mosaics, which are drawn underneath the rest.
    public func hitTest(_ point: CGPoint, in annotations: [Annotation], tolerance: CGFloat) -> Int? {
        let frontToBack = annotations.indices.reversed()
        let reach = tolerance + lineWidth

        let onShape = frontToBack.first { index in
            switch annotations[index].shape {
            case let .arrow(from, to):
                return Geometry.distance(from: point, toSegmentFrom: from, to: to) <= reach
            case let .box(rect):
                return rect.insetBy(dx: -reach, dy: -reach).contains(point)
                    && !rect.insetBy(dx: reach, dy: reach).contains(point)
            case let .text(string, topLeft):
                return textBounds(string, topLeft: topLeft).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            case .mosaic:
                return false
            }
        }
        if let onShape { return onShape }

        let insideBox = frontToBack.first { index in
            guard case let .box(rect) = annotations[index].shape else { return false }
            return rect.contains(point)
        }
        if let insideBox { return insideBox }

        return frontToBack.first { index in
            guard case let .mosaic(rect) = annotations[index].shape else { return false }
            return rect.contains(point)
        }
    }
}
