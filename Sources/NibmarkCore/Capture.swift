import AppKit

/// A captured image and the number of pixels per point it was taken at.
public struct Capture {
    public let image: CGImage
    public let scale: CGFloat

    public init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
    }

    public var pointSize: NSSize {
        NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    }

    public var pngData: Data? {
        let representation = NSBitmapImageRep(cgImage: image)
        // Records the DPI, so Retina captures open at their on-screen size.
        representation.size = pointSize
        return representation.representation(using: .png, properties: [:])
    }
}
