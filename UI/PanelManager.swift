import SwiftUI
import RogerCore

/// Manages the floating NSPanel overlay.
@MainActor
public final class PanelManager: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let hermesService: HermesService
    private var panel: NSPanel?

    public init(appState: AppState, hermesService: HermesService) {
        self.appState = appState
        self.hermesService = hermesService
        super.init()
        Task { await hermesService.checkAvailability() }
        setupPanel()
    }

    public func togglePanel() {
        guard let panel else { return }

        if panel.isVisible {
            // Conversational Interruption: If currently processing/speaking, stop current work and re-listen
            if appState.isSpeaking || appState.isProcessing {
                Task {
                    await hermesService.cancelCurrentRequest()
                }
                appState.showPanel()
                appState.viewState = .idle
                if appState.mode == .voice {
                    appState.viewState = .listening
                }
            } else {
                hidePanel()
            }
        } else {
            showPanel()
        }
    }

    public func showPanel() {
        guard let panel else { return }
        centerPanel(panel)
        panel.makeKeyAndOrderFront(nil)
        appState.showPanel()
        NSApp.activate(ignoringOtherApps: true)
    }

    public func hidePanel() {
        panel?.orderOut(nil)
        appState.hidePanel()
    }

    // MARK: - NSWindowDelegate

    public func windowShouldClose(_: NSWindow) -> Bool {
        hidePanel()
        return false
    }

    // MARK: - Private

    private func setupPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 230),
            styleMask: [.nonactivatingPanel, .titled, .closable, .utilityWindow, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let hostingView = NSHostingView(
            rootView: PanelContentView(
                appState: appState,
                hermesService: hermesService,
                onDismiss: { [weak self] in self?.hidePanel() }
            )
        )
        hostingView.frame = panel.contentView!.bounds
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView?.addSubview(hostingView)

        self.panel = panel
    }

    private func centerPanel(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(
            x: f.midX - panel.frame.width / 2,
            y: f.midY - panel.frame.height / 2
        ))
    }
}
