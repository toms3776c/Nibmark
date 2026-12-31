import AppKit
import NibmarkCore

/// The settings window: one shortcut per capture and the folder to save into.
@MainActor
public final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let store: SettingsStore
    private let hotKeys: HotKeyCenter
    /// Called after a change, with the modes whose shortcut is not working.
    private let onChange: ([CaptureMode]) -> Void
    private var recorders: [CaptureMode: ShortcutRecorder] = [:]
    let message = NSTextField(wrappingLabelWithString: "")
    private let folder = NSTextField(labelWithString: "")

    public init(store: SettingsStore, hotKeys: HotKeyCenter, onChange: @escaping ([CaptureMode]) -> Void) {
        self.store = store
        self.hotKeys = hotKeys
        self.onChange = onChange
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Nibmark 設定"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
        refresh()
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func show() {
        if window?.isVisible != true { apply() }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildContent(in window: NSWindow) {
        let rows: [[NSView]] = CaptureMode.allCases.map { mode in
            let recorder = ShortcutRecorder()
            recorder.widthAnchor.constraint(equalToConstant: 160).isActive = true
            recorder.onRecord = { [weak self] shortcut in self?.change(mode, to: shortcut) }
            // The current shortcuts must not fire while a new one is typed.
            recorder.onRecordingChanged = { [weak self] recording in
                if recording {
                    self?.message.stringValue = "Esc で取り消し、Delete でショートカットなし"
                    self?.message.textColor = .secondaryLabelColor
                    self?.hotKeys.unregisterAll()
                } else {
                    self?.apply()
                }
            }
            recorders[mode] = recorder
            return [NSTextField(labelWithString: mode.title), recorder]
        }
        let grid = NSGridView(views: rows)
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.columnSpacing = 12

        folder.lineBreakMode = .byTruncatingMiddle
        folder.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let choose = NSButton(title: "変更…", target: self, action: #selector(chooseFolder))
        let folderRow = NSStackView(views: [NSTextField(labelWithString: "保存先"), folder, choose])

        let reset = NSButton(title: "初期設定に戻す", target: self, action: #selector(resetAll))
        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let stack = NSStackView(views: [grid, message, folderRow, reset])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 420),
            message.widthAnchor.constraint(equalToConstant: 380),
            folderRow.widthAnchor.constraint(equalToConstant: 380),
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
    }

    func change(_ mode: CaptureMode, to shortcut: Shortcut?) {
        var problem: String?
        if let shortcut, let reason = shortcut.rejectionReason {
            problem = reason
        } else if let shortcut, let other = store.conflict(with: shortcut, for: mode) {
            problem = "\(shortcut.displayString) は「\(other.title)」で使っています"
        } else {
            store.setShortcut(shortcut, for: mode)
        }
        let failed = apply()
        if let problem { showProblem(problem) }
        if problem == nil, failed.contains(mode) { NSSound.beep() }
    }

    /// Registers the stored shortcuts and shows where things stand.
    @discardableResult
    private func apply() -> [CaptureMode] {
        let failed = hotKeys.register(store.shortcuts)
        refresh()
        if !failed.isEmpty {
            let names = failed.map(\.title).joined(separator: "、")
            showProblem("登録できないショートカットがあります: \(names)")
        }
        onChange(failed)
        return failed
    }

    private func refresh() {
        for (mode, recorder) in recorders {
            recorder.shortcut = store.shortcut(for: mode)
        }
        message.stringValue = "欄をクリックしてキーを押すと変更できます。"
        message.textColor = .secondaryLabelColor
        folder.stringValue = store.customSaveDirectory.map { ($0.path as NSString).abbreviatingWithTildeInPath }
            ?? "デスクトップ"
        folder.toolTip = store.customSaveDirectory?.path
    }

    private func showProblem(_ text: String) {
        message.stringValue = text
        message.textColor = .systemRed
    }

    @objc private func chooseFolder() {
        guard let window else { return }
        stopRecording()
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = try? store.saveDirectory()
        panel.prompt = "この場所に保存"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.store.setSaveDirectory(url)
            self?.refresh()
        }
    }

    @objc private func resetAll() {
        stopRecording()
        store.reset()
        apply()
    }

    private func stopRecording() {
        recorders.values.forEach { $0.stopRecording() }
    }

    // Leaving the window must bring the global shortcuts back.
    public func windowDidResignKey(_ notification: Notification) {
        stopRecording()
    }

    public func windowWillClose(_ notification: Notification) {
        stopRecording()
    }
}
