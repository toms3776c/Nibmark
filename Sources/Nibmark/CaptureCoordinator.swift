import AppKit
import NibmarkCore
import ScreenCaptureKit

/// Runs one capture from shortcut to thumbnail.
@MainActor
final class CaptureCoordinator {
    private let thumbnails = ThumbnailController()
    private var overlays: [OverlayPanel] = []
    private var isBusy = false
    private var didRequestAccess = false

    var hasUnsavedEdits: Bool { thumbnails.hasUnsavedEdits }

    func start(_ mode: CaptureMode) {
        guard !isBusy, ensureAccess() else { return }
        isBusy = true
        let screen = NSScreen.underMouse
        Task {
            do {
                switch mode {
                case .area: try await startAreaSelection()
                case .window: try await startWindowSelection()
                case .fullScreen: try await captureFullScreen(screen)
                }
            } catch {
                finish()
                show(error)
            }
        }
    }

    private func captureFullScreen(_ screen: NSScreen?) async throws {
        guard let screen, let displayID = screen.displayID else { throw CaptureError.displayNotFound }
        let content = try await ScreenCapturer.shareableContent()
        let capture = try await ScreenCapturer.capture(displayID: displayID, content: content)
        finish()
        thumbnails.show(capture, on: screen)
    }

    private func startAreaSelection() async throws {
        let content = try await ScreenCapturer.shareableContent()
        // Capture every screen before covering any of them.
        var frozen: [(NSScreen, Capture)] = []
        for screen in NSScreen.screens {
            guard let displayID = screen.displayID else { continue }
            frozen.append((screen, try await ScreenCapturer.capture(displayID: displayID, content: content)))
        }
        guard !frozen.isEmpty else { throw CaptureError.displayNotFound }

        present(frozen.map { screen, capture in
            let view = AreaSelectionView(capture: capture, size: screen.frame.size)
            view.onCancel = { [weak self] in self?.finish() }
            view.onSelect = { [weak self] selected in
                self?.finish()
                self?.thumbnails.show(selected, on: screen)
            }
            return OverlayPanel(screen: screen, view: view)
        })
    }

    private func startWindowSelection() async throws {
        let content = try await ScreenCapturer.shareableContent()
        let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = frontToBackWindows().filter { windows[$0.id] != nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0

        present(NSScreen.screens.map { screen in
            let targets = ordered.map { window in
                let frame = Geometry.appKitRect(fromCoreGraphics: window.bounds, primaryHeight: primaryHeight)
                return WindowSelectionView.Target(
                    windowID: window.id,
                    frame: frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
                )
            }
            let view = WindowSelectionView(targets: targets, size: screen.frame.size)
            view.onCancel = { [weak self] in self?.finish() }
            view.onSelect = { [weak self] windowID in
                guard let self, let window = windows[windowID] else { return }
                self.dismissOverlays()
                Task {
                    do {
                        let capture = try await ScreenCapturer.capture(window: window)
                        self.finish()
                        self.thumbnails.show(capture, on: screen)
                    } catch {
                        self.finish()
                        self.show(error)
                    }
                }
            }
            return OverlayPanel(screen: screen, view: view)
        })
    }

    /// Ordinary app windows, frontmost first. ScreenCaptureKit does not
    /// promise any order, so this comes from the window server.
    private func frontToBackWindows() -> [(id: CGWindowID, bounds: CGRect)] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info in
            guard
                let id = info[kCGWindowNumber as String] as? CGWindowID,
                let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dictionary),
                bounds.width >= 40, bounds.height >= 40
            else { return nil }
            return (id, bounds)
        }
    }

    private func present(_ panels: [OverlayPanel]) {
        overlays = panels
        panels.forEach { $0.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        let key = panels.first { NSMouseInRect(mouse, $0.frame, false) } ?? panels.first
        key?.makeKey()
    }

    private func dismissOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    private func finish() {
        dismissOverlays()
        isBusy = false
    }

    private func ensureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        // The first request shows the system's own dialog.
        if !didRequestAccess {
            didRequestAccess = true
            CGRequestScreenCaptureAccess()
            return false
        }
        let alert = NSAlert()
        alert.messageText = "画面収録の許可が必要です"
        alert.informativeText = "システム設定の「プライバシーとセキュリティ」>「画面収録とシステムオーディオ録音」で Nibmark を許可してから、Nibmark を再起動してください。"
        alert.addButton(withTitle: "システム設定を開く")
        alert.addButton(withTitle: "閉じる")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    private func show(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        NSAlert(error: error).runModal()
    }
}
