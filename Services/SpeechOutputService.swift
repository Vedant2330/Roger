import Foundation

/// High-level TTS orchestrator providing ElevenLabs speech output with automatic fallback to Apple AVSpeechSynthesizer.
@Observable
@MainActor
public final class SpeechOutputService {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String = ""
    public private(set) var activeProviderName: String = "ElevenLabs"

    private let primaryProvider: SpeechProvider
    private let fallbackProvider: SpeechProvider
    private var activeGenerationId = UUID()

    public init(
        primaryProvider: SpeechProvider? = nil,
        fallbackProvider: SpeechProvider? = nil
    ) {
        self.primaryProvider = primaryProvider ?? ElevenLabsSpeechProvider()
        self.fallbackProvider = fallbackProvider ?? AppleSpeechProvider()
    }

    /// Speak a response string, trying ElevenLabs first and falling back to Apple TTS automatically on any failure.
    public func speak(_ text: String, onFinish: (@Sendable () -> Void)? = nil) {
        let generation = UUID()
        activeGenerationId = generation

        let cleaned = SpeechSynthesizerManager.cleanTextForSpeech(text)
        guard !cleaned.isEmpty else {
            onFinish?()
            return
        }

        currentText = cleaned
        isSpeaking = true
        activeProviderName = primaryProvider.name

        print("[TTS] Provider: \(primaryProvider.name)")
        print("[TTS] Request started")

        Task {
            do {
                try await primaryProvider.speak(cleaned) { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.activeGenerationId == generation else { return }
                        print("[TTS] Playback completed")
                        self.isSpeaking = false
                        self.currentText = ""
                        onFinish?()
                    }
                }
            } catch {
                guard activeGenerationId == generation else { return }
                print("[TTS] \(primaryProvider.name) failed: \(error.localizedDescription)")
                print("[TTS] Falling back to \(fallbackProvider.name)")

                activeProviderName = fallbackProvider.name

                do {
                    try await fallbackProvider.speak(cleaned) { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self, self.activeGenerationId == generation else { return }
                            print("[TTS] Fallback playback completed")
                            self.isSpeaking = false
                            self.currentText = ""
                            onFinish?()
                        }
                    }
                } catch {
                    guard activeGenerationId == generation else { return }
                    print("[TTS] Fallback provider error: \(error.localizedDescription)")
                    self.isSpeaking = false
                    self.currentText = ""
                }
            }
        }
    }

    /// Interrupt and stop any ongoing TTS speech across all providers.
    public func stopSpeaking() {
        activeGenerationId = UUID()
        isSpeaking = false
        currentText = ""

        let primary = primaryProvider
        let fallback = fallbackProvider

        Task {
            await primary.stop()
            await fallback.stop()
        }
    }
}
