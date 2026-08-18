import Foundation

@Observable
@MainActor
public final class AppState {
    // MARK: - Enums

    public enum PanelVisibility: Equatable {
        case hidden
        case visible
    }

    public enum InteractionMode: Equatable {
        case voice
        case text
    }

    public enum ViewState: Equatable {
        case idle
        case listening
        case thinking
        case working
        case response(text: String)
        case speaking(text: String)
        case error(message: String)
    }

    // MARK: - Properties

    public var panelVisibility: PanelVisibility = .hidden
    public var mode: InteractionMode = .voice
    public var viewState: ViewState = .idle

    public var isProcessing: Bool {
        viewState == .thinking || viewState == .working
    }

    public var isListening: Bool {
        viewState == .listening
    }

    public var isSpeaking: Bool {
        if case .speaking = viewState { return true }
        return false
    }

    // Input & Output
    public var inputText: String = ""
    public var responseText: String = ""
    public var errorMessage: String?
    public var liveTranscript: String = ""
    public var audioLevel: Float = 0.0

    // Settings & Hermes Status
    public var voiceOutputEnabled: Bool = true
    public var hermesAvailable: Bool = false
    public var currentSessionId: String?

    public init() {}

    // MARK: - Actions

    public func showPanel() {
        panelVisibility = .visible
        errorMessage = nil
    }

    public func hidePanel() {
        panelVisibility = .hidden
        viewState = .idle
        inputText = ""
        liveTranscript = ""
        audioLevel = 0.0
        errorMessage = nil
    }

    public func togglePanel() {
        switch panelVisibility {
        case .hidden: showPanel()
        case .visible: hidePanel()
        }
    }

    public func switchToTextMode() {
        mode = .text
        if viewState == .listening {
            viewState = .idle
        }
    }

    public func switchToVoiceMode() {
        mode = .voice
    }

    public func cancelAllWork() {
        viewState = .idle
        inputText = ""
        liveTranscript = ""
        audioLevel = 0.0
        errorMessage = nil
    }
}
