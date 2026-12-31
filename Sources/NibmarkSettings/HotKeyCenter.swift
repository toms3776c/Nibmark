import AppKit
import Carbon.HIToolbox
import NibmarkCore

/// Global shortcuts through Carbon, which needs no Accessibility permission.
@MainActor
public final class HotKeyCenter {
    private var handler: ((CaptureMode) -> Void)?
    private var hotKeys: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?

    public init() {}

    public func start(handler: @escaping (CaptureMode) -> Void) {
        self.handler = handler
        guard eventHandler == nil else { return }

        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, let mode = CaptureMode(rawValue: hotKeyID.id) else { return status }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            // Carbon delivers hot key events on the main thread.
            MainActor.assumeIsolated {
                center.handler?(mode)
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    /// Replaces the registered shortcuts and returns the modes whose shortcut
    /// could not be registered.
    public func register(_ shortcuts: [CaptureMode: Shortcut]) -> [CaptureMode] {
        unregisterAll()
        var failed: [CaptureMode] = []
        for mode in CaptureMode.allCases {
            guard let shortcut = shortcuts[mode] else { continue }
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4E42_4D4B), id: mode.rawValue) // "NBMK"
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode),
                Self.carbonModifiers(shortcut.modifiers),
                id,
                GetApplicationEventTarget(),
                0,
                &reference
            )
            if status == noErr, let reference {
                hotKeys.append(reference)
            } else {
                failed.append(mode)
            }
        }
        return failed
    }

    public func unregisterAll() {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys = []
    }

    static func carbonModifiers(_ modifiers: Shortcut.Modifiers) -> UInt32 {
        var result = 0
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        if modifiers.contains(.command) { result |= cmdKey }
        return UInt32(result)
    }
}
