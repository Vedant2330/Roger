import Foundation

/// High-level TTS orchestrator providing local neural Kokoro speech output with automatic fallback to Apple AVSpeechSynthesizer.
@Observable
@MainActor
public final class SpeechOutputService {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String = ""
    public private(set) var activeProviderName: String = "Kokoro"

    private let primaryProvider: SpeechProvider
    private let fallbackProvider: SpeechProvider
    private var activeGenerationId = UUID()

    public init(
        primaryProvider: SpeechProvider? = nil,
        fallbackProvider: SpeechProvider? = nil
    ) {
        self.primaryProvider = primaryProvider ?? KokoroSpeechProvider()
        self.fallbackProvider = fallbackProvider ?? AppleSpeechProvider()
    }

    public func setActiveGenerationId(_ id: UUID) {
        self.activeGenerationId = id
    }

    /// Speak a response string, trying local Kokoro first and falling back to Apple TTS automatically on any failure.
    public func speak(_ text: String, generationId: UUID = UUID(), onFinish: (@Sendable () -> Void)? = nil) {
        let generation = generationId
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
        print("[TTS] Request started for generation \(generation.uuidString.prefix(8))")

        let fallback = fallbackProvider

        Task {
            guard self.activeGenerationId == generation else {
                print("[TTS] Request for generation \(generation.uuidString.prefix(8)) discarded before provider invocation")
                return
            }

            // Try primary provider (Kokoro)
            do {
                try await primaryProvider.speak(cleaned) { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.activeGenerationId == generation else {
                            print("[TTS] Playback completion for generation \(generation.uuidString.prefix(8)) ignored (stale)")
                            return
                        }
                        print("[TTS] Playback completed")
                        self.isSpeaking = false
                        self.currentText = ""
                        self.activeGenerationId = UUID()
                        onFinish?()
                    }
                }
            } catch {
                guard self.activeGenerationId == generation else {
                    print("[TTS] Primary provider error for stale generation \(generation.uuidString.prefix(8)) ignored")
                    return
                }
                print("[TTS] \(primaryProvider.name) failed: \(error.localizedDescription)")
                print("[TTS] Falling back to \(fallback.name)")

                activeProviderName = fallback.name

                do {
                    try await fallback.speak(cleaned) { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self, self.activeGenerationId == generation else {
                                print("[TTS] Fallback playback completion for generation \(generation.uuidString.prefix(8)) ignored (stale)")
                                return
                            }
                            print("[TTS] Fallback playback completed")
                            self.isSpeaking = false
                            self.currentText = ""
                            self.activeGenerationId = UUID()
                            onFinish?()
                        }
                    }
                } catch {
                    guard self.activeGenerationId == generation else { return }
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
