import Carbon.HIToolbox
import AppKit

/// Registers and manages global hotkeys (Carbon Event API for ⌥ Space, AppKit NSEvent for Push-to-Talk Option hold).
public final class HotkeyManager {
    private var hotkeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let handler: () -> Void
    private var onOptionKeyDown: (() -> Void)?
    private var onOptionKeyUp: (() -> Void)?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var isOptionPressed: Bool = false

    public init(
        handler: @escaping () -> Void,
        onOptionKeyDown: (() -> Void)? = nil,
        onOptionKeyUp: (() -> Void)? = nil
    ) {
        self.handler = handler
        self.onOptionKeyDown = onOptionKeyDown
        self.onOptionKeyUp = onOptionKeyUp
    }

    deinit {
        unregisterHotkey()
        stopMonitoringFlags()
    }

    /// Register ⌥ Space as the global hotkey and start monitoring Option modifier flags.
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
        if status != noErr {
            print("[Roger] Failed to register hotkey: \(status)")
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
        if status2 != noErr {
            print("[Roger] Failed to install hotkey handler: \(status2)")
        }

        startMonitoringFlags()
    }

    public func unregisterHotkey() {
        if let ref = hotkeyRef { UnregisterEventHotKey(ref); hotkeyRef = nil }
        if let ref = eventHandlerRef { RemoveEventHandler(ref); eventHandlerRef = nil }
        stopMonitoringFlags()
    }

    private func startMonitoringFlags() {
        stopMonitoringFlags()

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(event)
            }
        }

        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(event)
            }
            return event
        }
    }

    private func stopMonitoringFlags() {
        if let monitor = globalFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            globalFlagsMonitor = nil
        }
        if let monitor = localFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            localFlagsMonitor = nil
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let optionIsDown = event.modifierFlags.contains(.option)
        if optionIsDown && !isOptionPressed {
            isOptionPressed = true
            onOptionKeyDown?()
        } else if !optionIsDown && isOptionPressed {
            isOptionPressed = false
            onOptionKeyUp?()
        }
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
