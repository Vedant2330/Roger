import Foundation
import RogerCore

@main
struct SpeechOutputTests {
    static func main() async {
        print("=== Roger TTS & SpeechOutputService Unit Tests ===")

        // 1. Test Key Resolution
        print("1. Testing ElevenLabs API Key Resolution...")
        let apiKey = ElevenLabsSpeechProvider.resolveApiKey()
        let voiceId = ElevenLabsSpeechProvider.resolveVoiceId()
        let modelId = ElevenLabsSpeechProvider.resolveModelId()

        print("   Key found: \(apiKey != nil ? "YES (Redacted)" : "NO")")
        print("   Voice ID: \(voiceId)")
        print("   Model ID: \(modelId)")
        assert(modelId == "eleven_flash_v2_5", "Model ID should resolve to eleven_flash_v2_5")
        assert(!voiceId.isEmpty, "Voice ID should not be empty")
        print("   [PASSED] API key, Model ID, and Voice ID resolution verified.")

        // 2. Test SpeechProvider Protocols
        print("2. Testing AppleSpeechProvider & ElevenLabsSpeechProvider instances...")
        let appleProvider = await MainActor.run { AppleSpeechProvider() }
        let elevenProvider = ElevenLabsSpeechProvider()

        await MainActor.run {
            assert(appleProvider.name == "Apple")
            assert(elevenProvider.name == "ElevenLabs")
        }
        print("   [PASSED] Provider names verified.")

        // 3. Test SpeechOutputService Failover (Missing Key / Invalid Endpoint / Network Error -> Fallback to Apple)
        print("3. Testing SpeechOutputService Fallback...")
        let mockFailingProvider = MockFailingSpeechProvider()
        let mockFallbackProvider = MockSuccessSpeechProvider(name: "AppleMock")

        let service = await MainActor.run {
            SpeechOutputService(primaryProvider: mockFailingProvider, fallbackProvider: mockFallbackProvider)
        }

        let expectation = Task { @MainActor in
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                service.speak("Test fallback utterance") {
                    continuation.resume()
                }
            }
        }

        await expectation.value

        await MainActor.run {
            assert(service.activeProviderName == "AppleMock", "Service should have fallen back to AppleMock")
            assert(!service.isSpeaking, "Service should reset isSpeaking after completion")
        }
        print("   [PASSED] SpeechOutputService failover to fallback provider verified.")

        // 4. Test TTS Cancellation
        print("4. Testing SpeechOutputService Cancellation...")
        let mockSlowProvider = MockSlowSpeechProvider()
        let serviceCancel = await MainActor.run {
            SpeechOutputService(primaryProvider: mockSlowProvider, fallbackProvider: mockFallbackProvider)
        }

        await MainActor.run {
            serviceCancel.speak("Slow utterance")
            assert(serviceCancel.isSpeaking == true, "Service should be speaking")
            serviceCancel.stopSpeaking()
            assert(serviceCancel.isSpeaking == false, "Service should reset isSpeaking immediately on stop")
        }
        print("   [PASSED] SpeechOutputService cancellation verified.")

        print("\n=== ALL TTS UNIT TESTS PASSED SUCCESSFULLY! ===")
    }
}

// MARK: - Mocks for Testing

final class MockFailingSpeechProvider: SpeechProvider, @unchecked Sendable {
    let name = "FailingElevenLabs"

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        throw SpeechProviderError.missingApiKey
    }

    func stop() async {}
}

final class MockSuccessSpeechProvider: SpeechProvider, @unchecked Sendable {
    let name: String

    init(name: String) {
        self.name = name
    }

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
        onFinish?()
    }

    func stop() async {}
}

final class MockSlowSpeechProvider: SpeechProvider, @unchecked Sendable {
    let name = "SlowElevenLabs"

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        try? await Task.sleep(nanoseconds: 5_000_000_000) // 5s
        onFinish?()
    }

    func stop() async {}
}
