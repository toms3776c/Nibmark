import AppKit
import Carbon.HIToolbox

/// Global shortcuts through Carbon, which needs no Accessibility permission.
@MainActor
final class HotKeyCenter {
    private var handler: ((CaptureMode) -> Void)?
    private var hotKeys: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?

    /// Returns the modes whose shortcut could not be registered.
    func register(handler: @escaping (CaptureMode) -> Void) -> [CaptureMode] {
        self.handler = handler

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

        var failed: [CaptureMode] = []
        for mode in CaptureMode.allCases {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4E42_4D4B), id: mode.rawValue) // "NBMK"
            let status = RegisterEventHotKey(
                mode.keyCode,
                UInt32(controlKey | shiftKey),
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
}
