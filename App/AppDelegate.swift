import SwiftUI
import Carbon.HIToolbox
import RogerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panelManager: PanelManager?
    private var hotkeyManager: HotkeyManager?
    private var hermesService: HermesService?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dock-less menu bar app
        NSApp.setActivationPolicy(.accessory)

        let appState = AppState()
        let service = HermesService()
        self.hermesService = service

        panelManager = PanelManager(appState: appState, hermesService: service)
        hotkeyManager = HotkeyManager { [weak self] in
            self?.panelManager?.togglePanel()
        }
        hotkeyManager?.registerHotkey()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Coordinated Application Shutdown
        let semaphore = DispatchSemaphore(value: 0)

        Task { @MainActor in
            if let service = self.hermesService {
                await service.cancelCurrentRequest()
            }
            semaphore.signal()
        }

        // Allow up to 1.5 seconds for graceful process cancellation & cleanup before exit
        _ = semaphore.wait(timeout: .now() + 1.5)
    }
}
