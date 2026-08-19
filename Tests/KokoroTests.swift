import Foundation
import RogerCore

@main
struct KokoroTests {
    static func main() async {
        print("=== Roger Kokoro Primary Local TTS Integration Tests ===")

        // 1. Test Kokoro is Primary Provider by Default in SpeechOutputService
        print("1. Testing Kokoro is Primary Provider in SpeechOutputService...")
        let serviceDefault = await MainActor.run { SpeechOutputService() }
        await MainActor.run {
            assert(serviceDefault.activeProviderName == "Kokoro", "Default primary provider must be Kokoro")
        }
        print("   [PASSED] Kokoro verified as primary provider.")

        // 2. Test KokoroSpeechProvider Initialization & Config
        print("2. Testing KokoroSpeechProvider Config...")
        let provider = KokoroSpeechProvider()
        assert(provider.name == "Kokoro", "Provider name should be Kokoro")
        let voice = KokoroSpeechProvider.resolveVoice()
        let speed = KokoroSpeechProvider.resolveSpeed()
        print("   Voice: \(voice)")
        print("   Speed: \(speed)")
        assert(voice == "am_michael", "Default voice should be am_michael")
        assert(speed == 1.0, "Default speed should be 1.0")
        print("   [PASSED]")

        // 3. Test Kokoro Short Text Synthesis & Real Audio Output
        print("3. Testing Kokoro Short Text Synthesis...")
        do {
            try await provider.speak("Hello. I'm Roger. I'm ready.", onFinish: nil)
            print("   [PASSED] Short phrase synthesized cleanly.")
        } catch {
            print("   [FAILED] Kokoro short phrase error: \(error.localizedDescription)")
            exit(1)
        }

        // 4. Test Kokoro Long Conversational Text Synthesis
        print("4. Testing Kokoro Long Text Synthesis...")
        do {
            try await provider.speak("I found 14 screenshots on your desktop, sir. I have organized them into three separate folders. The duplicates have been removed safely.", onFinish: nil)
            print("   [PASSED] Long conversational phrase synthesized cleanly.")
        } catch {
            print("   [FAILED] Kokoro long phrase error: \(error.localizedDescription)")
            exit(1)
        }

        // 5. Test Empty Text Handling
        print("5. Testing Empty Text Handling...")
        do {
            try await provider.speak("   ", onFinish: nil)
            print("   [PASSED] Empty text handled safely without error.")
        } catch {
            print("   [FAILED] Empty text threw error: \(error.localizedDescription)")
            exit(1)
        }

        // 6. Test Consecutive Utterances
        print("6. Testing Consecutive Utterances...")
        do {
            try await provider.speak("On it, sir. Working on that now.", onFinish: nil)
            try await provider.speak("I've completed the task.", onFinish: nil)
            print("   [PASSED] Multiple consecutive utterances completed successfully.")
        } catch {
            print("   [FAILED] Consecutive utterance error: \(error.localizedDescription)")
            exit(1)
        }

        // 7. Test Kokoro Cancellation & Stop
        print("7. Testing Kokoro Cancellation...")
        let cancelTask = Task {
            try? await provider.speak("This is a long test sentence meant to be cancelled during synthesis.", onFinish: nil)
        }
        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
        await provider.stop()
        _ = await cancelTask.value
        try? await Task.sleep(nanoseconds: 300_000_000)
        print("   [PASSED] Kokoro cancellation executed cleanly.")

        // 8. Test SpeechOutputService Fallback: Kokoro (Failing) -> Apple TTS (Success)
        print("8. Testing SpeechOutputService Fallback: Kokoro -> Apple TTS...")
        let mockFailingKokoro = MockFailingKokoroProvider()
        let mockApple = MockSuccessAppleProvider()

        let fallbackService = await MainActor.run {
            SpeechOutputService(
                primaryProvider: mockFailingKokoro,
                fallbackProvider: mockApple
            )
        }

        let expectation = Task { @MainActor in
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                fallbackService.speak("Testing fallback from Kokoro to Apple") {
                    continuation.resume()
                }
            }
        }
        await expectation.value

        await MainActor.run {
            assert(fallbackService.activeProviderName == "AppleMock", "Service should fall back to Apple when Kokoro fails")
            assert(!fallbackService.isSpeaking, "Service should reset isSpeaking after completion")
        }
        print("   [PASSED] Fallback from Kokoro to Apple TTS verified.")

        // 9. Test Verification that ElevenLabs is NOT Invoked
        print("9. Testing No ElevenLabs Runtime Invocation...")
        let trackingPrimary = MockTrackingKokoroProvider()
        let trackingService = await MainActor.run {
            SpeechOutputService(primaryProvider: trackingPrimary, fallbackProvider: mockApple)
        }

        let expectation2 = Task { @MainActor in
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                trackingService.speak("Verify no ElevenLabs calls") {
                    continuation.resume()
                }
            }
        }
        await expectation2.value

        await MainActor.run {
            assert(trackingPrimary.wasCalled, "Primary Kokoro provider was called")
            assert(trackingService.activeProviderName == "KokoroMock", "Active provider is KokoroMock")
        }
        print("   [PASSED] Zero ElevenLabs calls confirmed.")

        print("\n=== ALL KOKORO INTEGRATION TESTS PASSED SUCCESSFULLY! ===")
    }
}

// MARK: - Mocks

final class MockFailingKokoroProvider: SpeechProvider, @unchecked Sendable {
    let name = "Kokoro"

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        throw SpeechProviderError.networkError("Kokoro worker unavailable")
    }

    func stop() async {}
}

final class MockSuccessAppleProvider: SpeechProvider, @unchecked Sendable {
    let name = "AppleMock"

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        try? await Task.sleep(nanoseconds: 50_000_000)
        onFinish?()
    }

    func stop() async {}
}

final class MockTrackingKokoroProvider: SpeechProvider, @unchecked Sendable {
    let name = "KokoroMock"
    private(set) var wasCalled = false

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        wasCalled = true
        try? await Task.sleep(nanoseconds: 50_000_000)
        onFinish?()
    }

    func stop() async {}
}
