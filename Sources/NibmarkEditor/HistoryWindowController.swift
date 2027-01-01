import AppKit
import NibmarkCore

/// The list of past captures, from which one can be copied, saved or edited
/// again.
@MainActor
public final class HistoryWindowController: NSWindowController, NSWindowDelegate,
    NSTableViewDataSource, NSTableViewDelegate, NSMenuItemValidation
{
    private let history: HistoryStore
    private let settings: SettingsStore
    private let pasteboard: NSPasteboard
    private let onEdit: (Capture) -> Void
    private(set) var entries: [HistoryEntry] = []
    private var thumbnails: [String: NSImage] = [:]
    let table = HistoryTableView()
    let empty = NSTextField(labelWithString: "")
    let status = NSTextField(labelWithString: "")
    let deleteButton = NSButton(title: "削除", target: nil, action: nil)
    let clearButton = NSButton(title: "すべて消去…", target: nil, action: nil)
    let copyButton = NSButton(title: "コピー", target: nil, action: nil)
    let saveButton = NSButton(title: "保存", target: nil, action: nil)
    let editButton = NSButton(title: "編集", target: nil, action: nil)
    /// Replaced by tests, which cannot answer an alert.
    var confirmsClearing: @MainActor () -> Bool = HistoryWindowController.runClearAlert

    public init(
        history: HistoryStore,
        settings: SettingsStore = SettingsStore(),
        pasteboard: NSPasteboard = .general,
        onEdit: @escaping (Capture) -> Void
    ) {
        self.history = history
        self.settings = settings
        self.pasteboard = pasteboard
        self.onEdit = onEdit
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Nibmark 撮影履歴"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 520, height: 240)
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func show() {
        status.stringValue = ""
        reload()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(table)
    }

    /// Reads the history again, keeping the selection.
    public func reload() {
        let selected = Set(selection.map(\.id))
        history.prune(limit: settings.historyLimit)
        entries = history.entries()
        table.reloadData()
        let rows = entries.indices.filter { selected.contains(entries[$0].id) }
        table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
        empty.stringValue = settings.historyLimit == .off
            ? "撮影履歴はオフです。「設定…」の「保存」で枚数を選ぶと残ります。"
            : "撮影履歴はありません。"
        empty.isHidden = !entries.isEmpty
        updateButtons()
    }

    private func buildContent(in window: NSWindow) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("capture"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 72
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openRow)
        table.onDelete = { [weak self] in self?.removeSelected() }
        table.onOpen = { [weak self] in self?.editSelected() }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true

        let actions: [(NSButton, Selector)] = [
            (deleteButton, #selector(removeSelected)),
            (clearButton, #selector(clearAll)),
            (copyButton, #selector(copySelected)),
            (saveButton, #selector(saveSelected)),
            (editButton, #selector(editSelected)),
        ]
        for (button, action) in actions {
            button.target = self
            button.action = action
        }
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [deleteButton, clearButton, status, copyButton, saveButton, editButton])

        empty.textColor = .secondaryLabelColor

        let content = NSView()
        for view in [scroll, bar, empty] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -10),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        window.contentView = content
    }

    private var selection: [HistoryEntry] {
        table.selectedRowIndexes.filter { entries.indices.contains($0) }.map { entries[$0] }
    }

    private func updateButtons() {
        let count = selection.count
        for button in [copyButton, saveButton, editButton] {
            button.isEnabled = count == 1
        }
        deleteButton.isEnabled = count > 0
        clearButton.isEnabled = !entries.isEmpty
    }

    /// The selected image, when exactly one is selected. Reports one that can no
    /// longer be read.
    private func selectedCapture() -> Capture? {
        let selected = selection
        guard selected.count == 1 else { return nil }
        guard let capture = history.capture(for: selected[0]) else {
            NSSound.beep()
            reload()
            status.stringValue = "画像を読み込めませんでした"
            return nil
        }
        return capture
    }

    @objc func copySelected() {
        guard let capture = selectedCapture() else { return }
        guard CaptureExporter.copy(capture, to: pasteboard) else { return NSSound.beep() }
        status.stringValue = "コピーしました"
    }

    @objc func saveSelected() {
        guard let capture = selectedCapture() else { return }
        do {
            let url = try CaptureExporter.save(capture, settings: settings)
            status.stringValue = "保存しました: \(url.lastPathComponent)"
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc func editSelected() {
        guard let capture = selectedCapture() else { return }
        onEdit(capture)
    }

    @objc private func openRow() {
        // A double click below the last row is not on anything.
        guard table.clickedRow >= 0 else { return }
        editSelected()
    }

    @objc func removeSelected() {
        let ids = selection.map(\.id)
        guard !ids.isEmpty else { return }
        history.remove(ids)
        table.deselectAll(nil)
        status.stringValue = ""
        reload()
    }

    @objc func clearAll() {
        guard confirmsClearing() else { return }
        history.removeAll()
        status.stringValue = ""
        reload()
    }

    // ⌘C and ⌘S arrive here from the main menu.
    @objc func copy(_ sender: Any?) { copySelected() }
    @objc func saveImage(_ sender: Any?) { saveSelected() }

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        selection.count == 1
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        entries.count
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        let preview = NSImageView()
        preview.image = thumbnail(for: entry)
        preview.imageScaling = .scaleProportionallyDown

        let title = NSTextField(labelWithString: Self.title(for: entry))
        let detail = NSTextField(labelWithString: "\(entry.pixelWidth) × \(entry.pixelHeight) ピクセル")
        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 4

        let cell = NSStackView(views: [preview, text])
        cell.spacing = 12
        cell.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 112),
            preview.heightAnchor.constraint(equalToConstant: 64),
        ])
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        status.stringValue = ""
        updateButtons()
    }

    static func title(for entry: HistoryEntry) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "M月d日(E) HH:mm:ss"
        var parts = [formatter.string(from: entry.date)]
        if let app = entry.appName { parts.append(app) }
        if entry.isEdited { parts.append("編集済み") }
        return parts.joined(separator: "  ")
    }

    private func thumbnail(for entry: HistoryEntry) -> NSImage? {
        // An edited entry is rewritten under the same id.
        let key = "\(entry.id) \(entry.recordedAt.timeIntervalSinceReferenceDate)"
        if let cached = thumbnails[key] { return cached }
        guard let image = history.thumbnail(for: entry, maxPixels: 224) else { return nil }
        let result = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
        thumbnails[key] = result
        return result
    }

    // Captures made while the window was in the background show up.
    public func windowDidBecomeKey(_ notification: Notification) {
        reload()
    }

    public func windowWillClose(_ notification: Notification) {
        thumbnails = [:]
    }

    private static func runClearAlert() -> Bool {
        let alert = NSAlert()
        alert.messageText = "撮影履歴をすべて消去しますか?"
        alert.informativeText = "消去した画像は元に戻せません。保存済みのファイルは残ります。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "消去")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }
}

/// Adds the Delete and Return keys to the list.
final class HistoryTableView: NSTableView {
    var onDelete: (() -> Void)?
    var onOpen: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117: onDelete?()
        case 36, 76: onOpen?()
        default: super.keyDown(with: event)
        }
    }
}
