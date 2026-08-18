import Foundation

/// Protocol for speech synthesis (TTS) providers.
public protocol SpeechProvider: Sendable {
    var name: String { get }
    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws
    func stop() async
}

public enum SpeechProviderError: Error, LocalizedError {
    case missingApiKey
    case invalidEndpoint
    case httpError(statusCode: Int, message: String)
    case networkError(String)
    case audioPlaybackError(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingApiKey:
            "ElevenLabs API Key is missing or empty"
        case .invalidEndpoint:
            "Invalid ElevenLabs endpoint URL"
        case .httpError(let code, let msg):
            "ElevenLabs HTTP \(code): \(msg)"
        case .networkError(let msg):
            "ElevenLabs network error: \(msg)"
        case .audioPlaybackError(let msg):
            "ElevenLabs audio playback error: \(msg)"
        case .cancelled:
            "TTS request was cancelled"
        }
    }
}
