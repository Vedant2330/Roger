import Foundation
import RogerCore

@main
struct CancellationTests {
    static func main() async {
        print("=== Roger Cancellation & Lifecycle Unit Tests ===")

        let hermesService = await MainActor.run { HermesService() }
        let appState = await MainActor.run { AppState() }

        // 1. Test HermesCLITransport Cancellation
        print("1. Testing HermesCLITransport Process Cancellation...")
        let transport = HermesCLITransport()
        let isAvailable = await transport.checkAvailability()
        print("   Hermes available: \(isAvailable)")

        if isAvailable {
            let task = Task {
                try? await transport.sendRequest("Sleep for 10 seconds")
            }

            // Give process 500ms to start
            try? await Task.sleep(nanoseconds: 500_000_000)

            print("   Invoking transport.cancelCurrentRequest()...")
            await transport.cancelCurrentRequest()

            let result = await task.value
            assert(result?.isCancelled == true || result?.exitCode == 143, "Process was not cancelled cleanly")
            print("   [PASSED] Process cancellation terminated process cleanly (exit code \(result?.exitCode ?? -1)).")
        }

        // 2. Test Idempotent Cancel Calls
        print("2. Testing Idempotent Cancel Calls...")
        await transport.cancelCurrentRequest()
        await transport.cancelCurrentRequest()
        await transport.cancelCurrentRequest()
        print("   [PASSED] Idempotent cancel calls executed safely without crash.")

        // 3. Test HermesService Request Cancellation
        print("3. Testing HermesService.cancelCurrentRequest()...")
        if isAvailable {
            let serviceTask = Task { @MainActor in
                try? await hermesService.sendRequest("Sleep for 10 seconds")
            }

            try? await Task.sleep(nanoseconds: 500_000_000)

            await MainActor.run {
                assert(hermesService.isProcessing == true, "Service should be processing")
            }

            print("   Invoking hermesService.cancelCurrentRequest()...")
            await hermesService.cancelCurrentRequest()

            await MainActor.run {
                assert(hermesService.isProcessing == false, "Service should reset processing to false")
            }

            _ = await serviceTask.value
            print("   [PASSED] HermesService request cancellation verified.")
        }

        // 4. Test AppState cancelAllWork Lifecycle
        print("4. Testing AppState.cancelAllWork()...")
        await MainActor.run {
            appState.viewState = .thinking
            appState.cancelAllWork()
            assert(appState.viewState == .idle, "viewState should reset to .idle")
            assert(appState.inputText.isEmpty)
            assert(appState.liveTranscript.isEmpty)
        }
        print("   [PASSED] AppState cancelAllWork verified.")

        // 5. Test TTS Text Cleaner
        print("5. Testing SpeechSynthesizerManager.cleanTextForSpeech...")
        let raw = "```code``` # Heading\n\nHello world!"
        let cleaned = SpeechSynthesizerManager.cleanTextForSpeech(raw)
        assert(!cleaned.contains("```"), "Code block not stripped")
        assert(!cleaned.contains("#"), "Heading hash symbol not stripped")
        print("   [PASSED] Speech text cleaning verified: \"\(cleaned)\"")

        print("\n=== ALL CANCELLATION & LIFECYCLE TESTS PASSED! ===")
    }
}
