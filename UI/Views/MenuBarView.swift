import SwiftUI
import RogerCore

/// Menu bar dropdown for Roger.
struct MenuBarView: View {
    @Bindable var appState: AppState

    var body: some View {
        Button("Open Roger") {
            appState.showPanel()
        }
        .keyboardShortcut("o", modifiers: .command)

        Divider()

        Toggle("Voice Responses", isOn: $appState.voiceOutputEnabled)

        Button("Clear Conversation Context") {
            appState.currentSessionId = nil
        }

        Divider()

        Button("Check Hermes Status…") {
            Task { await checkStatus() }
        }

        Divider()

        Button("Quit Roger") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func checkStatus() async {
        let hermesService = HermesService()
        await hermesService.checkAvailability()

        let alert = NSAlert()
        if hermesService.isAvailable {
            alert.messageText = "Hermes Available"
            alert.informativeText = "Hermes Agent CLI is installed and ready."
            alert.alertStyle = .informational
        } else {
            alert.messageText = "Hermes Not Available"
            alert.informativeText = "Hermes executable not found. Please install Hermes to use Roger."
            alert.alertStyle = .warning
        }
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
