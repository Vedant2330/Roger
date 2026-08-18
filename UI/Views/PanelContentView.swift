import SwiftUI
import RogerCore

/// The primary voice-first assistant surface for Roger with adaptive sizing and multi-layered depth.
struct PanelContentView: View {
    @Bindable var appState: AppState
    let hermesService: HermesService
    let onDismiss: () -> Void
    let onResize: (CGSize) -> Void

    @State private var speechManager = SpeechManager()
    @State private var speechOutputService = SpeechOutputService()
    @FocusState private var isInputFocused: Bool

    // State-aware adaptive dimensions
    private var currentDimensions: CGSize {
        switch appState.viewState {
        case .thinking, .working:
            return CGSize(width: 420, height: 140)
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
                    speechManager.stopListeningImmediately()
                    speechOutputService.stopSpeaking()
                    appState.viewState = .idle
                    isInputFocused = true
                } else if newMode == .voice && appState.panelVisibility == .visible {
                    startVoiceListening()
                }
            }

            // Voice Output Toggle
            Button {
                appState.voiceOutputEnabled.toggle()
                if !appState.voiceOutputEnabled && speechOutputService.isSpeaking {
                    speechOutputService.stopSpeaking()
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
        if let permError = speechManager.permissionError, appState.mode == .voice {
            permissionErrorView(permError)
        } else {
            switch appState.viewState {
            case .listening:
                ListeningView(
                    transcript: speechManager.transcript,
                    audioLevel: speechManager.audioLevel,
                    onSwitchToText: {
                        appState.switchToTextMode()
                    },
                    onSubmitTranscript: {
                        let text = speechManager.transcript
                        speechManager.stopListeningAndSubmit()
                        if !text.isEmpty {
                            processQuery(text)
                        }
                    }
                )

            case .thinking, .working:
                ThinkingView(onStopWork: {
                    emergencyStop()
                })

            case .speaking(let text):
                SpeakingView(
                    responseText: appState.responseText,
                    speakingText: text,
                    onStop: {
                        speechOutputService.stopSpeaking()
                        appState.viewState = .response(text: appState.responseText)
                    }
                )

            case .response(let text):
                RogerResponseView(
                    responseText: text,
                    onSpeak: {
                        speakResponse(text)
                    },
                    onNewRequest: {
                        if appState.mode == .voice {
                            startVoiceListening()
                        } else {
                            appState.viewState = .idle
                            isInputFocused = true
                        }
                    }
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
                    startVoiceListening()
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
                if appState.mode == .voice {
                    startVoiceListening()
                } else {
                    appState.viewState = .idle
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
            if appState.mode == .voice && hermesService.isAvailable {
                startVoiceListening()
            } else {
                isInputFocused = true
            }
        }
    }

    private func onPanelHide() {
        emergencyStop()
    }

    private func handleEscapeKey() {
        if appState.isProcessing {
            emergencyStop()
        } else if speechManager.isListening {
            speechManager.stopListeningImmediately()
            appState.viewState = .idle
        } else if speechOutputService.isSpeaking {
            speechOutputService.stopSpeaking()
            appState.viewState = .response(text: appState.responseText)
        } else {
            onDismiss()
        }
    }

    private func emergencyStop() {
        speechManager.stopListeningImmediately()
        speechOutputService.stopSpeaking()
        Task {
            await hermesService.cancelCurrentRequest()
        }
        appState.cancelAllWork()
    }

    private func startVoiceListening() {
        speechOutputService.stopSpeaking()
        appState.viewState = .listening

        Task {
            await speechManager.startListening { finalTranscript in
                Task { @MainActor in
                    processQuery(finalTranscript)
                }
            }
        }
    }

    private func submitTextInput() {
        let query = appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, hermesService.isAvailable else { return }
        processQuery(query)
    }

    private func processQuery(_ query: String) {
        speechManager.stopListeningImmediately()
        speechOutputService.stopSpeaking()

        appState.viewState = .thinking
        appState.inputText = ""
        appState.responseText = ""
        appState.errorMessage = nil

        Task {
            do {
                let response = try await hermesService.sendRequest(query)
                if response.isSuccess {
                    appState.responseText = response.text
                    if appState.voiceOutputEnabled {
                        speakResponse(response.text)
                    } else {
                        appState.viewState = .response(text: response.text)
                    }
                } else if response.isCancelled {
                    appState.viewState = .idle
                } else {
                    appState.viewState = .error(message: response.error ?? "Unknown error")
                }
            } catch is CancellationError {
                appState.viewState = .idle
            } catch {
                appState.viewState = .error(message: error.localizedDescription)
            }
        }
    }

    private func speakResponse(_ text: String) {
        appState.viewState = .speaking(text: text)
        speechOutputService.speak(text) {
            Task { @MainActor in
                if case .speaking = appState.viewState {
                    appState.viewState = .response(text: text)
                }
            }
        }
    }
}
