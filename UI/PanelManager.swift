import SwiftUI
import RogerCore

/// Manages the floating NSPanel overlay.
@MainActor
public final class PanelManager: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let hermesService: HermesService
    private let taskManager: TaskManager
    private let conversationController: ConversationController
    private let voiceController: VoiceInteractionController?
    private var panel: NSPanel?

    public init(
        appState: AppState,
        hermesService: HermesService,
        taskManager: TaskManager? = nil,
        conversationController: ConversationController? = nil,
        voiceController: VoiceInteractionController? = nil
    ) {
        self.appState = appState
        self.hermesService = hermesService
        let tm = taskManager ?? TaskManager(hermesService: hermesService)
        self.taskManager = tm
        let cc = conversationController ?? ConversationController(taskManager: tm)
        self.conversationController = cc
        self.voiceController = voiceController ?? VoiceInteractionController(
            appState: appState,
            conversationController: cc,
            taskManager: tm
        )
        super.init()
        Task { await hermesService.checkAvailability() }
        setupPanel()
    }

    public func togglePanel() {
        guard let panel else { return }

        if panel.isVisible {
            // Conversational Interruption: If currently processing/speaking, stop current work and return to idle
            if appState.isSpeaking || appState.isProcessing {
                Task {
                    await hermesService.cancelCurrentRequest()
                }
                voiceController?.cancel()
                appState.showPanel()
                appState.viewState = .idle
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

    public func updatePanelSize(_ size: CGSize) {
        guard let panel else { return }
        let currentFrame = panel.frame
        if abs(currentFrame.width - size.width) < 0.5 && abs(currentFrame.height - size.height) < 0.5 {
            return
        }

        let deltaW = size.width - currentFrame.width
        let deltaH = size.height - currentFrame.height

        let newFrame = NSRect(
            x: currentFrame.origin.x - (deltaW / 2),
            y: currentFrame.origin.y - deltaH,
            width: size.width,
            height: size.height
        )

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(newFrame, display: true)
        }
    }

    // MARK: - NSWindowDelegate

    public func windowShouldClose(_: NSWindow) -> Bool {
        hidePanel()
        return false
    }

    // MARK: - Private

    private func setupPanel() {
        let initialSize = CGSize(width: 440, height: 180)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.nonactivatingPanel, .titled, .closable, .miniaturizable, .fullSizeContentView],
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
                taskManager: taskManager,
                conversationController: conversationController,
                voiceController: voiceController,
                onDismiss: { [weak self] in self?.hidePanel() },
                onResize: { [weak self] newSize in self?.updatePanelSize(newSize) }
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
