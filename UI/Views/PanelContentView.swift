import SwiftUI
import RogerCore

/// The primary voice-first assistant surface for Roger with adaptive sizing and multi-layered depth.
struct PanelContentView: View {
    @Bindable var appState: AppState
    let hermesService: HermesService
    let taskManager: TaskManager
    let conversationController: ConversationController
    let voiceController: VoiceInteractionController?
    let onDismiss: () -> Void
    let onResize: (CGSize) -> Void

    @FocusState private var isInputFocused: Bool

    init(
        appState: AppState,
        hermesService: HermesService,
        taskManager: TaskManager? = nil,
        conversationController: ConversationController? = nil,
        voiceController: VoiceInteractionController? = nil,
        onDismiss: @escaping () -> Void,
        onResize: @escaping (CGSize) -> Void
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
        self.onDismiss = onDismiss
        self.onResize = onResize
    }

    // State-aware adaptive dimensions
    private var currentDimensions: CGSize {
        if let active = taskManager.activeSnapshot, active.state.isActive {
            switch active.state {
            case .working:
                return CGSize(width: 440, height: 170)
            case .waitingForClarification, .waitingForConfirmation:
                return CGSize(width: 480, height: 240)
            case .waitingForPermission:
                return CGSize(width: 440, height: 180)
            default:
                break
            }
        }

        switch appState.viewState {
        case .thinking, .working:
            return CGSize(width: 440, height: 170)
        case .listening, .idle, .error:
            return CGSize(width: 440, height: 180)
        case .speaking, .response:
            return CGSize(width: 480, height: 240)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            mainContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Material.ultraThinMaterial)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.80))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .onAppear {
            onPanelAppear()
            onResize(currentDimensions)
        }
        .onChange(of: appState.viewState) { _, _ in
            onResize(currentDimensions)
        }
        .onChange(of: appState.panelVisibility) { _, newVisibility in
            if newVisibility == .visible {
                onPanelAppear()
                onResize(currentDimensions)
            } else {
                onPanelHide()
            }
        }
        .onExitCommand {
            handleEscapeKey()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("Roger")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Circle()
                    .fill(hermesService.isAvailable ? Color.green : Color.red)
                    .frame(width: 6, height: 6)
                    .accessibilityLabel(hermesService.isAvailable ? "Hermes connected" : "Hermes unavailable")
            }
            .padding(.leading, 64)

            Spacer()

            // Mode Selector: Voice vs Keyboard
            Picker("Mode", selection: $appState.mode) {
                Label("Voice", systemImage: "mic.fill").tag(AppState.InteractionMode.voice)
                Label("Type", systemImage: "keyboard").tag(AppState.InteractionMode.text)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 110)
            .onChange(of: appState.mode) { _, newMode in
                if newMode == .text {
                    voiceController?.cancel()
                    appState.viewState = .idle
                    isInputFocused = true
                }
            }

            // Voice Output Toggle
            Button {
                appState.voiceOutputEnabled.toggle()
                if !appState.voiceOutputEnabled {
                    voiceController?.stopSpeaking()
                }
            } label: {
                Image(systemName: appState.voiceOutputEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.caption)
                    .foregroundStyle(appState.voiceOutputEnabled ? .blue : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle Voice Response")
        }
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .frame(height: 34)
    }

    // MARK: - Content Router

    @ViewBuilder
    private var mainContent: some View {
        if let permError = voiceController?.speechManager.permissionError, appState.mode == .voice {
            permissionErrorView(permError)
        } else if let active = taskManager.activeSnapshot, active.state == .working {
            // TaskSnapshot.state == .working takes VISUAL PRIORITY!
            ThinkingView(
                snapshot: active,
                onStopWork: {
                    emergencyStop()
                }
            )
        } else {
            switch appState.viewState {
            case .listening:
                ListeningView(
                    transcript: voiceController?.speechManager.transcript ?? "",
                    audioLevel: voiceController?.speechManager.audioLevel ?? 0.0,
                    onSwitchToText: {
                        appState.switchToTextMode()
                    },
                    onSubmitTranscript: {
                        if let vc = voiceController {
                            let text = vc.speechManager.transcript
                            vc.handleOptionKeyUp()
                            if !text.isEmpty && vc.state == .idle {
                                processQuery(text)
                            }
                        }
                    }
                )

            case .thinking, .working:
                ThinkingView(
                    snapshot: taskManager.activeSnapshot,
                    onStopWork: {
                        emergencyStop()
                    }
                )

            case .speaking(let text):
                if taskManager.activeSnapshot?.state == .working {
                    ThinkingView(
                        snapshot: taskManager.activeSnapshot,
                        onStopWork: {
                            emergencyStop()
                        }
                    )
                } else {
                    SpeakingView(
                        responseText: appState.responseText,
                        speakingText: text,
                        onStop: {
                            voiceController?.stopSpeaking()
                            appState.viewState = .response(text: appState.responseText)
                        }
                    )
                }

            case .response(let text):
                let isConfirmation = taskManager.activeSnapshot?.state == .waitingForConfirmation
                let warning = taskManager.activeSnapshot?.warningDescription
                let displayText = appState.responseText.isEmpty ? text : appState.responseText
                RogerResponseView(
                    responseText: displayText,
                    warningDescription: warning,
                    onSpeak: {
                        speakResponse(displayText)
                    },
                    onNewRequest: {
                        appState.viewState = .idle
                        if appState.mode == .text {
                            isInputFocused = true
                        }
                    },
                    onConfirmAction: isConfirmation ? { approved in
                        processQuery(approved ? "Yes" : "No")
                    } : nil
                )

            case .error(let message):
                errorView(message)

            case .idle:
                if appState.mode == .voice {
                    ListeningView(
                        transcript: "",
                        audioLevel: 0.0,
                        onSwitchToText: { appState.switchToTextMode() },
                        onSubmitTranscript: {}
                    )
                } else {
                    textInputView
                }
            }
        }
    }

    // MARK: - Text Input Fallback View

    private var textInputView: some View {
        VStack(spacing: 12) {
            Spacer()

            TextField("Ask Hermes anything...", text: $appState.inputText)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($isInputFocused)
                .onSubmit { submitTextInput() }
                .padding(.horizontal, 16)

            Spacer()

            HStack {
                Button {
                    appState.switchToVoiceMode()
                    appState.viewState = .idle
                } label: {
                    Label("Voice mode", systemImage: "mic.fill")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)

                Spacer()

                if !appState.inputText.isEmpty {
                    Button(action: submitTextInput) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hermesService.isAvailable)
                    .foregroundStyle(.blue)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Permission Error View

    private func permissionErrorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "mic.slash.fill")
                .font(.title2)
                .foregroundStyle(.orange)

            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            Button("Use Keyboard Instead") {
                appState.switchToTextMode()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()
        }
    }

    // MARK: - Error View

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.orange)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Try Again") {
                appState.errorMessage = nil
                appState.viewState = .idle
                if appState.mode == .text {
                    isInputFocused = true
                }
            }
            .buttonStyle(.bordered)

            Spacer()
        }
    }

    // MARK: - Actions & Concurrency

    private func onPanelAppear() {
        Task {
            await hermesService.checkAvailability()
            if let active = taskManager.activeSnapshot {
                switch active.state {
                case .working:
                    appState.viewState = .thinking
                case .completed:
                    if let text = active.resultText {
                        appState.responseText = text
                        appState.viewState = .response(text: text)
                    }
                case .waitingForClarification:
                    if let prompt = active.clarificationPrompt {
                        appState.responseText = prompt
                        appState.viewState = .response(text: prompt)
                    }
                case .waitingForConfirmation:
                    if let prompt = active.confirmationPrompt {
                        appState.responseText = prompt
                        appState.viewState = .response(text: prompt)
                    }
                case .waitingForPermission:
                    if let desc = active.permissionDescription {
                        appState.viewState = .error(message: "Permission needed: \(desc)")
                    }
                case .failed:
                    if let err = active.errorText {
                        appState.viewState = .error(message: err)
                    }
                case .idle, .cancelled:
                    if appState.mode == .text {
                        isInputFocused = true
                    }
                }
            } else if appState.mode == .text {
                isInputFocused = true
            }
        }
    }

    private func onPanelHide() {
        // Hiding the panel does NOT cancel background tasks; only stops local voice listening & TTS
        voiceController?.cancel()
    }

    private func handleEscapeKey() {
        if appState.isProcessing {
            emergencyStop()
        } else if voiceController?.state == .listening {
            voiceController?.cancel()
        } else if voiceController?.state == .speaking {
            voiceController?.stopSpeaking()
            appState.viewState = .response(text: appState.responseText)
        } else {
            onDismiss()
        }
    }

    private func emergencyStop() {
        voiceController?.cancel()
        Task {
            await taskManager.cancelActiveTask()
        }
        appState.cancelAllWork()
    }

    private func submitTextInput() {
        let query = appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, hermesService.isAvailable else { return }
        appState.inputText = ""
        processQuery(query)
    }

    private func processQuery(_ query: String) {
        if let vc = voiceController {
            vc.submitTranscript(query)
        } else {
            appState.viewState = .thinking
            appState.inputText = ""
            appState.errorMessage = nil

            Task {
                let convResponse = await conversationController.handleUserInput(query)
                let rogerResp = convResponse.rogerResponse

                if rogerResp.shouldDisplay {
                    appState.responseText = rogerResp.displayText
                }

                if appState.voiceOutputEnabled && rogerResp.shouldSpeak && !rogerResp.spokenText.isEmpty {
                    speakResponse(rogerResp.spokenText)
                }
            }
        }
    }

    private func speakResponse(_ text: String, onFinish: (() -> Void)? = nil) {
        if let vc = voiceController {
            vc.speakResponse(text)
        } else {
            if taskManager.activeSnapshot?.state == .working {
                appState.viewState = .thinking
            } else {
                appState.viewState = .speaking(text: text)
            }
            onFinish?()
        }
    }
}
