import Foundation
import SwiftUI
import AppKit

public enum VoiceInteractionState: Equatable, CustomStringConvertible {
    case idle
    case presenting
    case listening
    case processing
    case speaking
    case interrupted

    public var description: String {
        switch self {
        case .idle: return "idle"
        case .presenting: return "presenting"
        case .listening: return "listening"
        case .processing: return "processing"
        case .speaking: return "speaking"
        case .interrupted: return "interrupted"
        }
    }
}

/// Authoritative Push-to-Talk lifecycle controller, transcript accumulator, and interaction state machine for Roger.
@Observable
@MainActor
public final class VoiceInteractionController {
    public private(set) var state: VoiceInteractionState = .idle
    public private(set) var currentTranscript: String = ""
    public private(set) var audioLevel: Float = 0.0

    public private(set) var isOptionHeld: Bool = false
    public private(set) var accumulatedFinalText: String = ""
    public private(set) var currentSegmentPartialText: String = ""

    public let appState: AppState
    public let speechManager: SpeechManager
    public let speechOutputService: SpeechOutputService
    public let conversationController: ConversationController
    public let taskManager: TaskManager
    public let responseCoordinator: ResponseCoordinator
    public var onPresentUI: (() -> Void)?

    private var optionHoldTimer: Timer?
    private var holdThreshold: TimeInterval = 0.15
    private var activeLogicalSessionId = UUID()
    public private(set) var activeRequestGenerationId = UUID()
    private var hasSubmittedCurrentSession: Bool = false

    public var fullLiveTranscript: String {
        Self.combineTranscripts(accumulated: accumulatedFinalText, partial: currentSegmentPartialText)
    }

    public init(
        appState: AppState,
        speechManager: SpeechManager? = nil,
        speechOutputService: SpeechOutputService? = nil,
        conversationController: ConversationController,
        taskManager: TaskManager,
        responseCoordinator: ResponseCoordinator? = nil,
        holdThreshold: TimeInterval = 0.15
    ) {
        self.appState = appState
        self.speechManager = speechManager ?? SpeechManager()
        self.speechOutputService = speechOutputService ?? SpeechOutputService()
        self.conversationController = conversationController
        self.taskManager = taskManager
        self.responseCoordinator = responseCoordinator ?? ResponseCoordinator()
        self.holdThreshold = holdThreshold
        setupTaskManagerObserver()
    }

    // MARK: - State Machine Transitions

    public func transition(to newState: VoiceInteractionState) {
        guard state != newState else { return }
        print("[VoiceInteraction] state: \(state) → \(newState)")
        state = newState

        switch newState {
        case .idle:
            appState.viewState = appState.responseText.isEmpty ? .idle : .response(text: appState.responseText)
        case .presenting:
            appState.showPanel()
            onPresentUI?()
        case .listening:
            appState.viewState = .listening
        case .processing:
            appState.viewState = .thinking
        case .speaking:
            break
        case .interrupted:
            break
        }
    }

    // MARK: - Hotkey & Key Event Handlers

    /// Handles Option + Space global hotkey (Summon Roger UI).
    public func handleOptionSpace() {
        cancelOptionHoldTimer()
        isOptionHeld = false
        responseCoordinator.cancelActiveTurn()
        activeRequestGenerationId = UUID()

        guard state == .idle || state == .presenting || state == .speaking || state == .listening else { return }

        if state == .listening {
            speechManager.stopListeningImmediately()
        } else if state == .speaking {
            speechOutputService.stopSpeaking()
        }

        let previousState = state
        print("[VoiceInteraction] state: \(previousState) → presenting")
        state = .presenting
        appState.showPanel()
        onPresentUI?()

        print("[VoiceInteraction] state: presenting → idle")
        state = .idle
        if appState.viewState == .listening {
            appState.viewState = .idle
        }
    }

    /// Handles Option key press (DOWN).
    public func handleOptionKeyDown() {
        guard !isOptionHeld else { return } // Idempotent key-repeat guard
        isOptionHeld = true
        let newGenId = UUID()
        activeRequestGenerationId = newGenId
        speechOutputService.setActiveGenerationId(newGenId)
        hasSubmittedCurrentSession = false
        responseCoordinator.startTurn(generationID: newGenId)

        cancelOptionHoldTimer()

        if state == .speaking {
            print("[VoiceInteraction] Option DOWN during TTS → interrupt")
            print("[VoiceInteraction] TTS cancelled")
            speechOutputService.stopSpeaking()
            responseCoordinator.cancelActiveTurn()
            let interruptGenId = UUID()
            activeRequestGenerationId = interruptGenId
            speechOutputService.setActiveGenerationId(interruptGenId)
            responseCoordinator.startTurn(generationID: interruptGenId)
            print("[VoiceInteraction] state: speaking → interrupted")
            state = .interrupted
            transition(to: .listening)
            print("[VoiceInteraction] Option DOWN → listening")
            startListeningSession()
            return
        }

        if state == .idle || state == .presenting {
            if holdThreshold > 0 {
                optionHoldTimer = Timer.scheduledTimer(withTimeInterval: holdThreshold, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.isOptionHeld else { return }
                        if self.state == .idle || self.state == .presenting {
                            print("[VoiceInteraction] Option DOWN → listening")
                            self.transition(to: .listening)
                            self.startListeningSession()
                        }
                    }
                }
            } else {
                print("[VoiceInteraction] Option DOWN → listening")
                transition(to: .listening)
                startListeningSession()
            }
        }
    }

    /// Handles Option key release (UP) — Sole authority for logical PTT submission.
    public func handleOptionKeyUp() {
        guard isOptionHeld || optionHoldTimer != nil || state == .listening else {
            if isOptionHeld { isOptionHeld = false }
            return
        }

        isOptionHeld = false
        cancelOptionHoldTimer()
        speechManager.silenceTimeoutSeconds = 1.4

        guard state == .listening else { return }

        print("[VoiceInteraction] Option UP → finalizing PTT transcript")
        let inFlightPartial = speechManager.transcript
        if !inFlightPartial.isEmpty {
            currentSegmentPartialText = inFlightPartial
        }

        let finalQuery = fullLiveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        speechManager.stopListeningImmediately()

        accumulatedFinalText = ""
        currentSegmentPartialText = ""
        currentTranscript = ""

        if finalQuery.isEmpty {
            print("[VoiceInteraction] Empty transcript on Option UP; cancelling")
            transition(to: .idle)
        } else {
            submitLogicalTranscript(finalQuery)
        }
    }

    // MARK: - Speech Listening & Multi-Segment PTT

    public func startListeningSession() {
        guard state == .listening else { return }

        activeLogicalSessionId = UUID()
        hasSubmittedCurrentSession = false
        accumulatedFinalText = ""
        currentSegmentPartialText = ""
        currentTranscript = ""
        audioLevel = 0.0
        speechManager.silenceTimeoutSeconds = isOptionHeld ? 5.0 : 1.4

        speechManager.onPartialTranscript = { [weak self] partialText in
            guard let self, self.state == .listening else { return }
            self.currentSegmentPartialText = partialText
            self.currentTranscript = self.fullLiveTranscript
        }

        speechManager.onSegmentComplete = { [weak self] segmentText in
            guard let self, self.state == .listening else { return }
            let trimmedSegment = segmentText.trimmingCharacters(in: .whitespacesAndNewlines)

            if self.isOptionHeld {
                print("[VoiceInteraction] Silence detected while Option held → continuing PTT")
                if !trimmedSegment.isEmpty {
                    self.accumulatedFinalText = Self.combineTranscripts(accumulated: self.accumulatedFinalText, partial: trimmedSegment)
                    self.currentSegmentPartialText = ""
                    self.currentTranscript = self.accumulatedFinalText
                    print("[VoiceInteraction] Recognition segment completed → accumulating transcript")
                }
                self.speechManager.restartRecognitionSegment()
            } else {
                if !trimmedSegment.isEmpty {
                    self.accumulatedFinalText = Self.combineTranscripts(accumulated: self.accumulatedFinalText, partial: trimmedSegment)
                    self.currentSegmentPartialText = ""
                }
                let finalQuery = self.fullLiveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                self.speechManager.stopListeningImmediately()
                if finalQuery.isEmpty {
                    self.transition(to: .idle)
                } else {
                    self.submitLogicalTranscript(finalQuery)
                }
            }
        }

        speechManager.startListeningSession()
    }

    public func submitLogicalTranscript(_ text: String) {
        guard !hasSubmittedCurrentSession else {
            print("[VoiceInteraction] Ignored duplicate PTT submission")
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            transition(to: .idle)
            return
        }

        hasSubmittedCurrentSession = true
        let requestGenId = activeRequestGenerationId
        speechOutputService.setActiveGenerationId(requestGenId)

        let turnContext = (responseCoordinator.activeContext?.generationID == requestGenId && responseCoordinator.activeContext != nil)
            ? responseCoordinator.activeContext!
            : responseCoordinator.startTurn(generationID: requestGenId)

        print("[VoiceInteraction] PTT submit exactly once: \"\(trimmed)\"")
        transition(to: .processing)

        appState.inputText = ""
        appState.errorMessage = nil

        Task {
            let response = await conversationController.handleUserInput(trimmed, generationID: requestGenId)
            guard self.activeRequestGenerationId == requestGenId else {
                print("[VoiceInteraction] Discarding stale conversation response for request generation \(requestGenId.uuidString.prefix(8))")
                return
            }

            let rogerResp = response.rogerResponse

            if rogerResp.shouldDisplay {
                appState.responseText = rogerResp.displayText
            }

            let taskID = response.snapshot?.taskID
            if appState.voiceOutputEnabled && rogerResp.shouldSpeak && !rogerResp.spokenText.isEmpty {
                if self.responseCoordinator.claimAndAcceptTurnResponse(context: turnContext, taskID: taskID) {
                    speakResponse(rogerResp.spokenText)
                } else {
                    print("[VoiceInteraction] Turn response not accepted by ResponseCoordinator")
                    if rogerResp.shouldDisplay {
                        appState.viewState = .response(text: rogerResp.displayText)
                    }
                    transition(to: .idle)
                }
            } else {
                if rogerResp.shouldDisplay {
                    appState.viewState = .response(text: rogerResp.displayText)
                }
                transition(to: .idle)
            }
        }
    }

    public func submitTranscript(_ text: String) {
        submitLogicalTranscript(text)
    }

    // MARK: - Transcript Deduplication Helper

    public static func combineTranscripts(accumulated: String, partial: String) -> String {
        let acc = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        let part = partial.trimmingCharacters(in: .whitespacesAndNewlines)

        if acc.isEmpty { return part }
        if part.isEmpty { return acc }

        if part == acc { return acc }
        if part.hasPrefix(acc) {
            return part
        }
        if acc.hasSuffix(part) {
            return acc
        }

        let accWords = acc.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        let partWords = part.components(separatedBy: .whitespaces).filter { !$0.isEmpty }

        let maxOverlap = min(accWords.count, partWords.count)
        var overlapSize = 0

        for size in stride(from: maxOverlap, through: 1, by: -1) {
            let accSuffix = accWords.suffix(size).map { $0.lowercased() }
            let partPrefix = partWords.prefix(size).map { $0.lowercased() }
            if accSuffix == partPrefix {
                overlapSize = size
                break
            }
        }

        if overlapSize > 0 {
            let remainingPartWords = partWords.dropFirst(overlapSize)
            if remainingPartWords.isEmpty {
                return acc
            }
            return (accWords + remainingPartWords).joined(separator: " ")
        }

        let combined = "\(acc) \(part)"
        return combined.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    // MARK: - TTS Playback

    public func speakResponse(_ text: String) {
        guard state == .processing || state == .idle || state == .speaking else { return }

        let requestGenId = activeRequestGenerationId

        let previousState = state
        print("[VoiceInteraction] state: \(previousState) → speaking")
        state = .speaking
        print("[VoiceInteraction] TTS started")

        if taskManager.activeSnapshot?.state == .working {
            appState.viewState = .thinking
        } else {
            appState.viewState = .speaking(text: text)
        }

        speechOutputService.speak(text, generationId: requestGenId) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.activeRequestGenerationId == requestGenId, self.state == .speaking else {
                    print("[VoiceInteraction] TTS completion for stale request generation \(requestGenId.uuidString.prefix(8)) ignored")
                    return
                }
                print("[VoiceInteraction] state: speaking → idle")
                self.state = .idle
                if self.taskManager.activeSnapshot?.state == .working {
                    self.appState.viewState = .thinking
                } else {
                    self.appState.viewState = .response(text: self.appState.responseText)
                }
            }
        }
    }

    public func stopSpeaking() {
        if state == .speaking {
            activeRequestGenerationId = UUID()
            speechOutputService.stopSpeaking()
            transition(to: .idle)
        }
    }

    public func cancel() {
        cancelOptionHoldTimer()
        isOptionHeld = false
        hasSubmittedCurrentSession = false
        responseCoordinator.cancelActiveTurn()
        activeRequestGenerationId = UUID()
        speechManager.stopListeningImmediately()
        speechOutputService.stopSpeaking()
        transition(to: .idle)
    }

    // MARK: - Private Helpers

    private func cancelOptionHoldTimer() {
        optionHoldTimer?.invalidate()
        optionHoldTimer = nil
    }

    private func setupTaskManagerObserver() {
        taskManager.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let snap = self.taskManager.activeSnapshot
                let taskID = event.taskID

                let shouldSpeak = self.responseCoordinator.evaluateTaskEventResponse(event: event, taskID: taskID)

                switch event {
                case .completedWithWarning(_, let warning, let resultText):
                    let rogerResp = ResponseComposer.compose(input: .taskCompletedWithWarning(warning: warning, resultText: resultText, snapshot: snap))
                    self.appState.responseText = rogerResp.displayText
                    if self.appState.voiceOutputEnabled && rogerResp.shouldSpeak && shouldSpeak {
                        let eventGenId = self.responseCoordinator.activeContext?.generationID ?? UUID()
                        self.activeRequestGenerationId = eventGenId
                        self.speechOutputService.setActiveGenerationId(eventGenId)
                        self.speakResponse(rogerResp.spokenText)
                    } else if rogerResp.shouldDisplay {
                        self.appState.viewState = .response(text: rogerResp.displayText)
                        self.transition(to: .idle)
                    }

                case .completed(_, let resultText):
                    let rogerResp = ResponseComposer.compose(input: .taskCompleted(resultText: resultText, snapshot: snap))
                    self.appState.responseText = rogerResp.displayText
                    if self.appState.voiceOutputEnabled && rogerResp.shouldSpeak && shouldSpeak {
                        let eventGenId = self.responseCoordinator.activeContext?.generationID ?? UUID()
                        self.activeRequestGenerationId = eventGenId
                        self.speechOutputService.setActiveGenerationId(eventGenId)
                        self.speakResponse(rogerResp.spokenText)
                    } else if rogerResp.shouldDisplay {
                        self.appState.viewState = .response(text: rogerResp.displayText)
                        self.transition(to: .idle)
                    }

                case .failed(_, let errorText):
                    let rogerResp = ResponseComposer.compose(input: .taskFailed(errorText: errorText, snapshot: snap))
                    self.appState.errorMessage = rogerResp.displayText
                    if self.appState.voiceOutputEnabled && rogerResp.shouldSpeak && shouldSpeak {
                        let eventGenId = self.responseCoordinator.activeContext?.generationID ?? UUID()
                        self.activeRequestGenerationId = eventGenId
                        self.speechOutputService.setActiveGenerationId(eventGenId)
                        self.speakResponse(rogerResp.spokenText)
                    } else if rogerResp.shouldDisplay {
                        self.appState.viewState = .error(message: rogerResp.displayText)
                        self.transition(to: .idle)
                    }

                case .clarificationRequested(_, let prompt):
                    let rogerResp = ResponseComposer.compose(input: .clarificationPrompt(prompt: prompt, snapshot: snap))
                    self.appState.responseText = rogerResp.displayText
                    self.appState.viewState = .response(text: rogerResp.displayText)
                    if self.appState.voiceOutputEnabled && rogerResp.shouldSpeak && shouldSpeak {
                        let eventGenId = self.responseCoordinator.activeContext?.generationID ?? UUID()
                        self.activeRequestGenerationId = eventGenId
                        self.speechOutputService.setActiveGenerationId(eventGenId)
                        self.speakResponse(rogerResp.spokenText)
                    } else {
                        self.transition(to: .idle)
                    }

                case .confirmationRequested(_, let prompt):
                    let rogerResp = ResponseComposer.compose(input: .confirmationPrompt(prompt: prompt, snapshot: snap))
                    self.appState.responseText = rogerResp.displayText
                    self.appState.viewState = .response(text: rogerResp.displayText)
                    if self.appState.voiceOutputEnabled && rogerResp.shouldSpeak && shouldSpeak {
                        let eventGenId = self.responseCoordinator.activeContext?.generationID ?? UUID()
                        self.activeRequestGenerationId = eventGenId
                        self.speechOutputService.setActiveGenerationId(eventGenId)
                        self.speakResponse(rogerResp.spokenText)
                    } else {
                        self.transition(to: .idle)
                    }

                case .permissionRequired(_, let desc):
                    let rogerResp = ResponseComposer.compose(input: .permissionRequired(description: desc, snapshot: snap))
                    self.appState.viewState = .error(message: rogerResp.displayText)
                    if self.appState.voiceOutputEnabled && rogerResp.shouldSpeak && shouldSpeak {
                        let eventGenId = self.responseCoordinator.activeContext?.generationID ?? UUID()
                        self.activeRequestGenerationId = eventGenId
                        self.speechOutputService.setActiveGenerationId(eventGenId)
                        self.speakResponse(rogerResp.spokenText)
                    } else {
                        self.transition(to: .idle)
                    }

                default:
                    break
                }
            }
        }
    }
}
