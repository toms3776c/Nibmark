import AppKit
import ScreenCaptureKit

/// A captured image and the number of pixels per point it was taken at.
struct Capture {
    let image: CGImage
    let scale: CGFloat

    var pointSize: NSSize {
        NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    }

    var pngData: Data? {
        let representation = NSBitmapImageRep(cgImage: image)
        // Records the DPI, so Retina captures open at their on-screen size.
        representation.size = pointSize
        return representation.representation(using: .png, properties: [:])
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static var underMouse: NSScreen? {
        let location = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(location, $0.frame, false) } ?? main
    }
}

enum CaptureError: LocalizedError {
    case displayNotFound

    var errorDescription: String? {
        switch self {
        case .displayNotFound: return "撮影するディスプレイが見つかりませんでした。"
        }
    }
}

enum ScreenCapturer {
    static func shareableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    /// Captures one display, leaving out this app's own windows.
    static func capture(displayID: CGDirectDisplayID, content: SCShareableContent) async throws -> Capture {
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound
        }
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        return try await capture(filter: filter)
    }

    static func capture(window: SCWindow) async throws -> Capture {
        try await capture(filter: SCContentFilter(desktopIndependentWindow: window))
    }

    private static func capture(filter: SCContentFilter) async throws -> Capture {
        let scale = CGFloat(filter.pointPixelScale)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(filter.contentRect.width * scale)
        configuration.height = Int(filter.contentRect.height * scale)
        configuration.showsCursor = false
        configuration.captureResolution = .best
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        return Capture(image: image, scale: scale)
    }
}
