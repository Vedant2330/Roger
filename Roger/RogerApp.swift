import SwiftUI
import RogerCore

@main
struct RogerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(appState: appState)
        } label: {
            Image(systemName: "brain.head.profile")
        }

        // Hidden window group — keeps app alive after all windows close
        WindowGroup {
            EmptyView()
        }
        .handlesExternalEvents(matching: [])
    }
}
