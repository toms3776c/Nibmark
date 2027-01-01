import AppKit
import NibmarkCore
import NibmarkEditor
import ScreenCaptureKit

/// An app window as the window server reports it.
private struct ScreenWindow {
    let id: CGWindowID
    /// In CoreGraphics coordinates.
    let bounds: CGRect
    let pid: pid_t
    let owner: String?
}

/// Runs one capture from shortcut to thumbnail or editor.
@MainActor
final class CaptureCoordinator {
    private let thumbnails: ThumbnailController
    private let toasts = ToastController()
    private var overlays: [OverlayPanel] = []
    private var isBusy = false
    private var didRequestAccess = false

    init(history: HistoryStore) {
        thumbnails = ThumbnailController(history: history)
    }

    var hasUnsavedEdits: Bool { thumbnails.hasUnsavedEdits }

    func editFromHistory(_ capture: Capture) {
        guard let screen = NSScreen.underMouse else { return }
        thumbnails.editFromHistory(capture, on: screen)
    }

    func start(_ mode: CaptureMode) {
        guard !isBusy, ensureAccess() else { return }
        isBusy = true
        // A notice left over from the last reading would be in the way.
        toasts.hide()
        let screen = NSScreen.underMouse
        // For the file name, as the screen is before anything covers it. A
        // window capture uses the chosen window's app instead.
        let windows = frontToBackWindows()
        Task { [self] in
            do {
                switch mode {
                case .area:
                    try await startAreaSelection { [weak self] selected, region, screen in
                        var selected = selected
                        selected.appName = self?.appName(showingIn: region, of: windows)
                        self?.thumbnails.present(selected, on: screen)
                    }
                case .text:
                    try await startAreaSelection { [weak self] selected, _, screen in
                        self?.copyText(in: selected, on: screen)
                    }
                case .window: try await startWindowSelection()
                case .fullScreen: try await captureFullScreen(screen, windows: windows)
                }
            } catch {
                finish()
                show(error)
            }
        }
    }

    private func captureFullScreen(_ screen: NSScreen?, windows: [ScreenWindow]) async throws {
        guard let screen, let displayID = screen.displayID else { throw CaptureError.displayNotFound }
        let content = try await ScreenCapturer.shareableContent()
        var capture = try await ScreenCapturer.capture(displayID: displayID, content: content)
        capture.appName = appName(showingIn: screen.frame, of: windows)
        finish()
        thumbnails.present(capture, on: screen)
    }

    /// `use` receives the selected region in global AppKit coordinates.
    private func startAreaSelection(then use: @escaping (Capture, CGRect, NSScreen) -> Void) async throws {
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
            view.onSelect = { [weak self] selected, selection in
                self?.finish()
                use(selected, selection.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), screen)
            }
            return OverlayPanel(screen: screen, view: view)
        })
    }

    /// Puts the text found in `capture` on the clipboard. The clipboard is left
    /// alone when there is none.
    private func copyText(in capture: Capture, on screen: NSScreen) {
        toasts.show("文字を読み取っています…", on: screen)
        let image = capture.image
        Task {
            do {
                let text = try await Task.detached(priority: .userInitiated) {
                    try TextRecognizer.recognize(in: image)
                }.value
                if text.isEmpty {
                    toasts.show("文字が見つかりませんでした", on: screen, for: 2.5)
                } else if CaptureExporter.copy(text: text) {
                    toasts.show("文字をコピーしました", detail: text, on: screen, for: 3)
                } else {
                    toasts.hide()
                    NSSound.beep()
                }
            } catch {
                toasts.hide()
                show(error)
            }
        }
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
                        var capture = try await ScreenCapturer.capture(window: window)
                        capture.appName = window.owningApplication?.applicationName
                        self.finish()
                        self.thumbnails.present(capture, on: screen)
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
    private func frontToBackWindows() -> [ScreenWindow] {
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
            let owner = info[kCGWindowOwnerName as String] as? String
            return ScreenWindow(id: id, bounds: bounds, pid: pid, owner: owner)
        }
    }

    /// The app seen most in `region`, or nil when only the desktop is there.
    /// The app last clicked may be somewhere else entirely.
    private func appName(showingIn region: CGRect, of windows: [ScreenWindow]) -> String? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let frames = windows.map { Geometry.appKitRect(fromCoreGraphics: $0.bounds, primaryHeight: primaryHeight) }
        guard let index = Geometry.mostVisible(in: region, frames: frames) else { return nil }
        let window = windows[index]
        return NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? window.owner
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
