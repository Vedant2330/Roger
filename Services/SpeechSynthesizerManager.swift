import Foundation
import AVFoundation

/// Manages native macOS text-to-speech output using AVSpeechSynthesizer.
@Observable
@MainActor
public final class SpeechSynthesizerManager: NSObject, AVSpeechSynthesizerDelegate {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String = ""

    private let synthesizer = AVSpeechSynthesizer()
    private var onFinish: (() -> Void)?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Speak a response string using native macOS speech synthesis.
    public func speak(_ text: String, onFinish: (() -> Void)? = nil) {
        stopSpeaking()

        let cleaned = Self.cleanTextForSpeech(text)
        guard !cleaned.isEmpty else {
            onFinish?()
            return
        }

        self.currentText = cleaned
        self.onFinish = onFinish

        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.1

        if let voice = AVSpeechSynthesisVoice(language: Locale.current.identifier) {
            utterance.voice = voice
        }

        isSpeaking = true
        synthesizer.speak(utterance)
    }

    /// Interrupt and stop any ongoing speech.
    public func stopSpeaking() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        currentText = ""
        onFinish = nil
    }

    // MARK: - Text Cleaning

    /// Strip raw code blocks, markdown headings, links, and backticks for clean, natural voice synthesis.
    public static func cleanTextForSpeech(_ text: String) -> String {
        var result = text

        // Remove code blocks ```...```
        result = result.replacingOccurrences(of: "```[\\s\\S]*?```", with: "", options: .regularExpression)

        // Remove inline backticks `code`
        result = result.replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)

        // Remove markdown headers (# Title)
        result = result.replacingOccurrences(of: "#{1,6}\\s*", with: "", options: .regularExpression)

        // Remove markdown links [Label](url) -> Label
        result = result.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^\\)]+\\)", with: "$1", options: .regularExpression)

        // Remove markdown bold/italic stars and underscores
        result = result.replacingOccurrences(of: "[\\*\\_]{1,3}", with: "", options: .regularExpression)

        // Remove bullet markers (* - +)
        result = result.replacingOccurrences(of: "(?m)^[\\*\\-\\+]\\s+", with: "", options: .regularExpression)

        // Normalize multiple spaces / newlines
        result = result.replacingOccurrences(of: "\\n{2,}", with: ". ", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\n", with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSpeaking = false
            self.currentText = ""
            let callback = self.onFinish
            self.onFinish = nil
            callback?()
        }
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSpeaking = false
            self.currentText = ""
            self.onFinish = nil
        }
    }
}
