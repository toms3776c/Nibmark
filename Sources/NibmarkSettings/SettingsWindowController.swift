import AppKit
import NibmarkCore

/// The pages of the settings window.
enum SettingsPage: Int, CaseIterable {
    case shortcuts
    case saving
    case afterCapture
    case general

    var title: String {
        switch self {
        case .shortcuts: return "ショートカット"
        case .saving: return "保存"
        case .afterCapture: return "撮影後"
        case .general: return "一般"
        }
    }
}

/// What to do with changes that were not saved when the window is going away.
enum UnsavedChoice {
    case save
    case discard
    case cancel
}

/// The settings window, one page per subject. Nothing changes until the save
/// button is pressed.
@MainActor
public final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    private let store: SettingsStore
    private let hotKeys: HotKeyCenter
    private let loginItem: LoginItem
    /// The system's login item state when it was last read.
    private var loginState: LoginItemState
    /// Called after registering, with the modes whose shortcut is not working.
    private let onChange: ([CaptureMode]) -> Void
    /// What the window shows, which may not be saved yet.
    private(set) var draft: SettingsDraft
    private var recorders: [CaptureMode: ShortcutRecorder] = [:]
    private var pages: [SettingsPage: NSView] = [:]
    let tabs = NSSegmentedControl()
    let saveButton = NSButton(title: "保存", target: nil, action: nil)
    let message = NSTextField(wrappingLabelWithString: "")
    private let folder = NSTextField(labelWithString: "")
    let openEditor = NSButton(checkboxWithTitle: "撮影後すぐに編集画面を開く", target: nil, action: nil)
    let timeouts = NSPopUpButton()
    let saveDismissed = NSButton(checkboxWithTitle: "自動で消すときは保存先に保存する", target: nil, action: nil)
    let presets = NSPopUpButton()
    let historyLimits = NSPopUpButton()
    let template = NSTextField(string: "")
    let preview = NSTextField(labelWithString: "")
    let launchAtLogin = NSButton(checkboxWithTitle: "ログイン時に起動する", target: nil, action: nil)
    let approvalNote = NSStackView()
    /// Replaced by tests, which cannot answer an alert.
    var askAboutUnsavedChanges: @MainActor () -> UnsavedChoice = SettingsWindowController.runUnsavedAlert

    public init(
        store: SettingsStore,
        hotKeys: HotKeyCenter,
        loginItem: LoginItem? = nil,
        onChange: @escaping ([CaptureMode]) -> Void
    ) {
        let loginItem = loginItem ?? SystemLoginItem()
        self.store = store
        self.hotKeys = hotKeys
        self.loginItem = loginItem
        self.onChange = onChange
        loginState = loginItem.state
        draft = store.draft
        draft.launchesAtLogin = loginState != .off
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

    /// What is in effect now.
    private var savedDraft: SettingsDraft {
        var saved = store.draft
        saved.launchesAtLogin = loginState != .off
        return saved
    }

    var hasUnsavedChanges: Bool { draft != savedDraft }

    public func show() {
        if window?.isVisible != true {
            loginState = loginItem.state
            draft = savedDraft
            registerSaved()
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildContent(in window: NSWindow) {
        tabs.segmentCount = SettingsPage.allCases.count
        tabs.trackingMode = .selectOne
        for page in SettingsPage.allCases {
            tabs.setLabel(page.title, forSegment: page.rawValue)
        }
        tabs.target = self
        tabs.action = #selector(choosePage)

        pages = [
            .shortcuts: shortcutsPage(),
            .saving: savingPage(),
            .afterCapture: afterCapturePage(),
            .general: generalPage(),
        ]
        // The pages lie on top of each other, so the window fits the largest
        // one and does not change size between them.
        let container = NSView()
        for page in pages.values {
            page.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(page)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                page.topAnchor.constraint(equalTo: container.topAnchor),
                page.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor),
            ])
        }
        let fill = container.heightAnchor.constraint(equalToConstant: 0)
        fill.priority = .defaultLow
        fill.isActive = true

        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let reset = NSButton(title: "初期設定に戻す", target: self, action: #selector(resetAll))
        saveButton.target = self
        saveButton.action = #selector(saveTapped)
        saveButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [reset, spacer, saveButton])

        let separator = NSBox()
        separator.boxType = .separator

        let stack = NSStackView(views: [tabs, container, separator, message, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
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
            container.widthAnchor.constraint(equalToConstant: 380),
            separator.widthAnchor.constraint(equalToConstant: 380),
            message.widthAnchor.constraint(equalToConstant: 380),
            // Room for two lines, so a message does not move the buttons.
            message.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
            buttons.widthAnchor.constraint(equalToConstant: 380),
        ])
        window.contentView = content
        showPage(.shortcuts)
        window.setContentSize(content.fittingSize)
    }

    private func pageStack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        return stack
    }

    private func shortcutsPage() -> NSView {
        let rows: [[NSView]] = CaptureMode.allCases.map { mode in
            let recorder = ShortcutRecorder()
            recorder.widthAnchor.constraint(equalToConstant: 160).isActive = true
            recorder.onRecord = { [weak self] shortcut in self?.change(mode, to: shortcut) }
            // The current shortcuts must not fire while a new one is typed.
            recorder.onRecordingChanged = { [weak self] recording in
                if recording {
                    // Return is a key to record here, not the save button.
                    self?.saveButton.keyEquivalent = ""
                    self?.message.stringValue = "Esc で取り消し、Delete でショートカットなし"
                    self?.message.textColor = .secondaryLabelColor
                    self?.hotKeys.unregisterAll()
                } else {
                    self?.saveButton.keyEquivalent = "\r"
                    self?.registerSaved()
                }
            }
            recorders[mode] = recorder
            return [NSTextField(labelWithString: mode.title), recorder]
        }
        let grid = NSGridView(views: rows)
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.columnSpacing = 12
        let hint = NSTextField(labelWithString: "欄をクリックしてキーを押すと変更できます。")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        return pageStack([grid, hint])
    }

    private func savingPage() -> NSView {
        folder.lineBreakMode = .byTruncatingMiddle
        folder.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let choose = NSButton(title: "変更…", target: self, action: #selector(chooseFolder))
        let folderRow = NSStackView(views: [NSTextField(labelWithString: "保存先"), folder, choose])

        presets.addItems(withTitles: FileNamePreset.allCases.map(\.title) + ["カスタム"])
        presets.target = self
        presets.action = #selector(choosePreset)
        let presetRow = NSStackView(views: [NSTextField(labelWithString: "ファイル名"), presets])

        template.delegate = self
        template.placeholderString = FileNaming.defaultTemplate
        let tokens: [NSView] = [FileNaming.dateToken, FileNaming.timeToken, FileNaming.appToken].map { token in
            let button = NSButton(title: token, target: self, action: #selector(insertToken))
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            return button
        }
        let tokenRow = NSStackView(views: [NSTextField(labelWithString: "追加")] + tokens)

        preview.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        preview.textColor = .secondaryLabelColor
        preview.lineBreakMode = .byTruncatingMiddle
        preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        historyLimits.addItems(withTitles: HistoryLimit.allCases.map(\.title))
        historyLimits.target = self
        historyLimits.action = #selector(chooseHistoryLimit)
        let historyRow = NSStackView(views: [NSTextField(labelWithString: "撮影履歴に残す枚数"), historyLimits])
        let historyNote = NSTextField(wrappingLabelWithString: "30日を過ぎた画像は消えます。「残さない」にして保存すると、今ある履歴も消えます。")
        historyNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        historyNote.textColor = .secondaryLabelColor
        historyNote.widthAnchor.constraint(equalToConstant: 380).isActive = true
        let separator = NSBox()
        separator.boxType = .separator

        let stack = pageStack([folderRow, presetRow, template, tokenRow, preview, separator, historyRow, historyNote])
        NSLayoutConstraint.activate([
            folderRow.widthAnchor.constraint(equalToConstant: 380),
            template.widthAnchor.constraint(equalToConstant: 380),
            preview.widthAnchor.constraint(equalToConstant: 380),
            separator.widthAnchor.constraint(equalToConstant: 380),
        ])
        return stack
    }

    private func afterCapturePage() -> NSView {
        openEditor.target = self
        openEditor.action = #selector(toggleOpenEditor)

        timeouts.addItems(withTitles: ThumbnailTimeout.allCases.map(\.title))
        timeouts.target = self
        timeouts.action = #selector(chooseTimeout)
        let timeoutRow = NSStackView(views: [NSTextField(labelWithString: "サムネイルを消すまで"), timeouts])

        saveDismissed.target = self
        saveDismissed.action = #selector(toggleSaveDismissed)

        return pageStack([openEditor, timeoutRow, saveDismissed])
    }

    private func generalPage() -> NSView {
        launchAtLogin.target = self
        launchAtLogin.action = #selector(toggleLaunchAtLogin)

        let note = NSTextField(wrappingLabelWithString: "システム設定でオフになっているため、自動では起動しません。")
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.widthAnchor.constraint(equalToConstant: 380).isActive = true
        let open = NSButton(title: "ログイン項目を開く…", target: self, action: #selector(openLoginItems))
        approvalNote.orientation = .vertical
        approvalNote.alignment = .leading
        approvalNote.setViews([note, open], in: .leading)

        return pageStack([launchAtLogin, approvalNote])
    }

    func showPage(_ page: SettingsPage) {
        stopRecording()
        // A hidden field must not keep taking the typing.
        window?.makeFirstResponder(nil)
        tabs.selectedSegment = page.rawValue
        for (other, view) in pages {
            view.isHidden = other != page
        }
    }

    @objc private func choosePage() {
        guard let page = SettingsPage(rawValue: tabs.selectedSegment) else { return }
        showPage(page)
    }

    func change(_ mode: CaptureMode, to shortcut: Shortcut?) {
        var problem: String?
        if let shortcut, let reason = shortcut.rejectionReason {
            problem = reason
        } else if let shortcut, let other = draft.conflict(with: shortcut, for: mode) {
            problem = "\(shortcut.displayString) は「\(other.title)」で使っています"
        } else {
            draft.shortcuts[mode] = shortcut
        }
        refresh()
        if let problem { showProblem(problem) }
    }

    /// Writes the draft and puts it into effect. False if a shortcut could not
    /// be registered.
    @discardableResult
    func save() -> Bool {
        stopRecording()
        // End any typing, so a blank name shows the default it stands for.
        window?.makeFirstResponder(nil)
        store.save(draft)
        let loginProblem = applyLaunchAtLogin()
        draft = savedDraft
        let failed = registerSaved()
        if let loginProblem { showProblem(loginProblem) }
        let succeeded = failed.isEmpty && loginProblem == nil
        if !succeeded { NSSound.beep() }
        return succeeded
    }

    /// Registers or removes the login item. Returns what went wrong, if anything.
    private func applyLaunchAtLogin() -> String? {
        let wanted = draft.launchesAtLogin
        guard wanted != (loginState != .off) else { return nil }
        var failure: Error?
        do {
            try loginItem.setEnabled(wanted)
        } catch {
            failure = error
        }
        loginState = loginItem.state
        // Waiting for approval counts as done: the page says what to do.
        guard let failure, wanted != (loginState != .off) else { return nil }
        return "ログイン時の起動を変更できませんでした: \(failure.localizedDescription)"
    }

    /// Registers the saved shortcuts and shows where things stand.
    @discardableResult
    private func registerSaved() -> [CaptureMode] {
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
            recorder.shortcut = draft.shortcuts[mode]
        }
        folder.stringValue = draft.saveDirectory.map { ($0.path as NSString).abbreviatingWithTildeInPath }
            ?? "デスクトップ"
        folder.toolTip = draft.saveDirectory?.path
        // Left alone while being typed in, so a blank field stays blank.
        if template.currentEditor() == nil {
            template.stringValue = draft.fileNameTemplate
        }
        openEditor.state = draft.opensEditorAfterCapture ? .on : .off
        if let index = ThumbnailTimeout.allCases.firstIndex(of: draft.thumbnailTimeout) {
            timeouts.selectItem(at: index)
        }
        saveDismissed.state = draft.savesDismissedThumbnails ? .on : .off
        if let index = HistoryLimit.allCases.firstIndex(of: draft.historyLimit) {
            historyLimits.selectItem(at: index)
        }
        launchAtLogin.state = draft.launchesAtLogin ? .on : .off
        approvalNote.isHidden = loginState != .needsApproval
        showFileName()
        showPending()
    }

    private func showPending() {
        let pending = hasUnsavedChanges
        saveButton.isEnabled = pending
        window?.isDocumentEdited = pending
        message.stringValue = pending ? "保存ボタンを押すまで反映されません。" : ""
        message.textColor = .secondaryLabelColor
    }

    /// Selects the preset matching the stored template and shows an example.
    private func showFileName() {
        let current = draft.fileNameTemplate
        let index = FileNamePreset.allCases.firstIndex { $0.template == current }
        presets.selectItem(at: index ?? FileNamePreset.allCases.count)
        let example = FileNaming.baseName(template: current, date: Date(), appName: "Safari")
        let onDuplicate = FileNaming.isFixedName(current) ? "上書きします" : "-2、-3 を付けます"
        preview.stringValue = "例: \(example).png(同じ名前があれば\(onDuplicate))"
        preview.toolTip = preview.stringValue
    }

    @objc private func saveTapped() {
        save()
    }

    @objc private func toggleOpenEditor() {
        stopRecording()
        draft.opensEditorAfterCapture = openEditor.state == .on
        showPending()
    }

    @objc func chooseTimeout() {
        stopRecording()
        let index = timeouts.indexOfSelectedItem
        guard ThumbnailTimeout.allCases.indices.contains(index) else { return }
        draft.thumbnailTimeout = ThumbnailTimeout.allCases[index]
        showPending()
    }

    @objc func chooseHistoryLimit() {
        stopRecording()
        let index = historyLimits.indexOfSelectedItem
        guard HistoryLimit.allCases.indices.contains(index) else { return }
        draft.historyLimit = HistoryLimit.allCases[index]
        showPending()
    }

    @objc private func toggleSaveDismissed() {
        stopRecording()
        draft.savesDismissedThumbnails = saveDismissed.state == .on
        showPending()
    }

    @objc private func toggleLaunchAtLogin() {
        stopRecording()
        draft.launchesAtLogin = launchAtLogin.state == .on
        showPending()
    }

    @objc private func openLoginItems() {
        loginItem.openSystemSettings()
    }

    @objc func choosePreset() {
        stopRecording()
        let index = presets.indexOfSelectedItem
        guard FileNamePreset.allCases.indices.contains(index) else {
            // Custom: leave the current template to be edited.
            window?.makeFirstResponder(template)
            return
        }
        // End any editing first, so the field takes the new value.
        window?.makeFirstResponder(nil)
        draft.fileNameTemplate = FileNamePreset.allCases[index].template
        refresh()
    }

    /// Puts the token where the cursor is, or at the end.
    @objc func insertToken(_ sender: NSButton) {
        stopRecording()
        if let editor = template.currentEditor() as? NSTextView {
            editor.insertText(sender.title, replacementRange: editor.selectedRange())
        } else {
            template.stringValue += sender.title
        }
        takeTemplate()
    }

    /// A blank template means the default.
    private func takeTemplate() {
        let text = template.stringValue
        let isBlank = text.trimmingCharacters(in: .whitespaces).isEmpty
        draft.fileNameTemplate = isBlank ? FileNaming.defaultTemplate : text
        showFileName()
        showPending()
    }

    public func controlTextDidChange(_ notification: Notification) {
        takeTemplate()
    }

    // A field left blank shows the default that is actually in use.
    public func controlTextDidEndEditing(_ notification: Notification) {
        template.stringValue = draft.fileNameTemplate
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
        panel.directoryURL = draft.saveDirectory ?? (try? store.saveDirectory())
        panel.prompt = "この場所に保存"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.draft.saveDirectory = URL(fileURLWithPath: url.path, isDirectory: true)
            self?.refresh()
        }
    }

    @objc private func resetAll() {
        stopRecording()
        window?.makeFirstResponder(nil)
        draft = SettingsDraft()
        refresh()
    }

    private func stopRecording() {
        recorders.values.forEach { $0.stopRecording() }
    }

    /// Asks what to do with unsaved changes. False means stay where we are.
    public func resolveUnsavedChanges() -> Bool {
        stopRecording()
        guard hasUnsavedChanges else { return true }
        switch askAboutUnsavedChanges() {
        case .save:
            return save()
        case .discard:
            window?.makeFirstResponder(nil)
            draft = savedDraft
            refresh()
            return true
        case .cancel:
            return false
        }
    }

    private static func runUnsavedAlert() -> UnsavedChoice {
        let alert = NSAlert()
        alert.messageText = "設定の変更を保存しますか?"
        alert.informativeText = "保存しないと、変更した内容は失われます。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "保存しない")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
    }

    // The login item may have been changed in System Settings meanwhile.
    public func windowDidBecomeKey(_ notification: Notification) {
        let state = loginItem.state
        guard state != loginState else { return }
        let untouched = draft.launchesAtLogin == (loginState != .off)
        loginState = state
        if untouched { draft.launchesAtLogin = state != .off }
        refresh()
    }

    // Leaving the window must bring the global shortcuts back.
    public func windowDidResignKey(_ notification: Notification) {
        stopRecording()
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        resolveUnsavedChanges()
    }

    public func windowWillClose(_ notification: Notification) {
        stopRecording()
    }
}
