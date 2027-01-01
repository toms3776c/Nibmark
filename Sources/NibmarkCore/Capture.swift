import AppKit

/// A captured image, the number of pixels per point it was taken at, and when
/// and from which app it was taken.
public struct Capture: Sendable {
    public let image: CGImage
    public let scale: CGFloat

    public let date: Date
    public var appName: String?

    public init(image: CGImage, scale: CGFloat, date: Date = Date(), appName: String? = nil) {
        self.image = image
        self.scale = scale
        self.date = date
        self.appName = appName
    }

    /// The same capture with its pixels changed, as by cropping or annotating.
    public func replacingImage(_ image: CGImage) -> Capture {
        Capture(image: image, scale: scale, date: date, appName: appName)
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
