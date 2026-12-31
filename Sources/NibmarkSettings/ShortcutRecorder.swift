import AppKit
import NibmarkCore

/// A button that shows a shortcut and, once clicked, takes the next key press.
final class ShortcutRecorder: NSButton {
    var shortcut: Shortcut? {
        didSet { updateTitle() }
    }
    /// Receives the new shortcut, or nil to remove it.
    var onRecord: ((Shortcut?) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?

    private(set) var isRecording = false {
        didSet {
            guard isRecording != oldValue else { return }
            updateTitle()
            onRecordingChanged?(isRecording)
        }
    }

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(startRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }

    @objc func startRecording() {
        window?.makeFirstResponder(self)
        isRecording = true
    }

    func stopRecording() {
        isRecording = false
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    /// Combinations with Command arrive here, ahead of the main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        record(event)
    }

    private func record(_ event: NSEvent) {
        guard let pressed = KeyMapping.shortcut(from: event) else { return }
        accept(pressed)
    }

    /// Esc alone cancels and Delete alone removes the shortcut.
    func accept(_ pressed: Shortcut) {
        stopRecording()
        if pressed.modifiers.isEmpty, pressed.keyCode == 53 { return }
        if pressed.modifiers.isEmpty, pressed.keyCode == 51 || pressed.keyCode == 117 {
            onRecord?(nil)
        } else {
            onRecord?(pressed)
        }
    }

    private func updateTitle() {
        title = isRecording ? "キーを押す…" : shortcut?.displayString ?? "なし"
    }
}
