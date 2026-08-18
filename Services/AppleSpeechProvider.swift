import Foundation
import AVFoundation

/// Speech provider wrapping native Apple AVSpeechSynthesizer.
@MainActor
public final class AppleSpeechProvider: SpeechProvider, @unchecked Sendable {
    public let name = "Apple"
    private let manager: SpeechSynthesizerManager

    public init(manager: SpeechSynthesizerManager? = nil) {
        self.manager = manager ?? SpeechSynthesizerManager()
    }

    public func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        await MainActor.run {
            manager.speak(text) {
                onFinish?()
            }
        }
    }

    public func stop() async {
        await MainActor.run {
            manager.stopSpeaking()
        }
    }
}
