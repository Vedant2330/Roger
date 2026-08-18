import Carbon.HIToolbox

/// Registers and manages a global hotkey (Carbon Event API).
public final class HotkeyManager {
    private var hotkeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let handler: () -> Void

    public init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    deinit {
        unregisterHotkey()
    }

    /// Register ⌥ Space as the global hotkey.
    public func registerHotkey() {
        var hotkeyID = EventHotKeyID()
        hotkeyID.signature = OSType(0x52475221) // "RGR!"
        hotkeyID.id = 1

        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotkeyID,
            GetEventDispatcherTarget(),
            0,
            &hotkeyRef
        )
        guard status == noErr else {
            print("[Roger] Failed to register hotkey: \(status)")
            return
        }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status2 = InstallEventHandler(
            GetEventDispatcherTarget(),
            _hotkeyCallback,
            1,
            &eventSpec,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
        guard status2 == noErr else {
            print("[Roger] Failed to install hotkey handler: \(status2)")
            return
        }
    }

    public func unregisterHotkey() {
        if let ref = hotkeyRef { UnregisterEventHotKey(ref); hotkeyRef = nil }
        if let ref = eventHandlerRef { RemoveEventHandler(ref); eventHandlerRef = nil }
    }

    fileprivate func invoke() {
        handler()
    }
}

// MARK: - C Callback

private func _hotkeyCallback(
    _: EventHandlerCallRef?,
    _: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return noErr }
    Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue().invoke()
    return noErr
}
