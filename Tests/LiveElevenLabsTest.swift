import Foundation
import RogerCore

@main
struct LiveElevenLabsTest {
    static func main() async {
        print("=== Roger Live ElevenLabs TTS Test ===")

        let apiKey = ElevenLabsSpeechProvider.resolveApiKey()
        let voiceId = ElevenLabsSpeechProvider.resolveVoiceId()
        let modelId = ElevenLabsSpeechProvider.resolveModelId()

        print("1. Checking ElevenLabs Credentials...")
        print("   API Key present: \(apiKey != nil ? "YES (Redacted)" : "NO")")
        print("   Voice ID: \(voiceId)")
        print("   Model ID: \(modelId)")

        guard let apiKey, !apiKey.isEmpty else {
            print("   ERROR: ELEVENLABS_API_KEY missing.")
            exit(1)
        }

        print("2. Testing Live ElevenLabs Synthesis for: 'Hello! I am Roger, your native macOS assistant.'...")
        let provider = ElevenLabsSpeechProvider()

        do {
            try await provider.speak("Hello! I am Roger, your native macOS assistant.", onFinish: nil)
            print("   [PASSED] Live ElevenLabs audio generated and played!")
        } catch {
            print("   [FAILED] ElevenLabs error: \(error.localizedDescription)")
            print("   Falling back to Apple TTS...")
            let apple = await MainActor.run { AppleSpeechProvider() }
            try? await apple.speak("Hello! I am Roger, your native macOS assistant.", onFinish: nil)
        }
    }
}
