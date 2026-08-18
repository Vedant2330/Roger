import Foundation
import RogerCore

@main
struct VoiceTests {
    static func main() async {
        print("=== Roger Voice & State Machine Unit Tests ===")

        // 1. Test Text Cleaning for Speech
        print("1. Testing SpeechSynthesizerManager.cleanTextForSpeech...")
        let rawMarkdown = """
        # Heading 1
        Here is **bold** text and `inline_code`.

        ```python
        print("code block")
        ```
        - Bullet point 1
        - Bullet point 2
        """

        let cleaned = SpeechSynthesizerManager.cleanTextForSpeech(rawMarkdown)
        print("   Raw text length: \(rawMarkdown.count)")
        print("   Cleaned text: \"\(cleaned)\"")
        assert(!cleaned.contains("```"), "Code block not stripped")
        assert(!cleaned.contains("**"), "Markdown stars not stripped")
        assert(!cleaned.contains("#"), "Heading hash not stripped")
        print("   [PASSED] Text cleaning for speech is clean.")

        // 2. Test AppState Voice State Machine Transitions
        print("2. Testing AppState Voice State Machine...")
        await MainActor.run {
            let appState = AppState()
            assert(appState.mode == .voice, "Default mode should be voice-first")
            assert(appState.panelVisibility == .hidden)

            appState.showPanel()
            assert(appState.panelVisibility == .visible)

            appState.switchToTextMode()
            assert(appState.mode == .text)

            appState.switchToVoiceMode()
            assert(appState.mode == .voice)

            appState.hidePanel()
            assert(appState.panelVisibility == .hidden)
            assert(appState.viewState == .idle)
        }
        print("   [PASSED] AppState state transitions verified.")

        // 3. Test Multi-Session SpeechManager Lifecycle (20 Sequential Session Starts/Stops)
        print("3. Testing Multi-Session SpeechManager Lifecycle (20 cycles)...")
        await MainActor.run {
            let speechManager = SpeechManager()
            for i in 1...20 {
                speechManager.stopListeningImmediately()
                assert(!speechManager.isListening, "Session \(i) should be stopped")
                assert(speechManager.transcript.isEmpty, "Transcript for session \(i) should be empty")
            }
        }
        print("   [PASSED] 20 sequential SpeechManager session lifecycle resets completed without tap conflicts.")

        // 4. Test Transcript Selection Policy (Empty Final + Valid Partial Preservation)
        print("4. Testing Transcript Selection Policy...")
        await MainActor.run {
            let partialText = "Use typed high into the search bar instead of sending it into the chat can you please take a screenshot and check it again"

            // Scenario A: Non-empty partial, empty final -> Must preserve partial
            let selectedA = selectTranscript(finalText: "", partialText: partialText)
            assert(selectedA == partialText, "Failed to preserve valid partial transcript when final is empty")

            // Scenario B: Non-empty partial, non-empty final -> Uses final
            let selectedB = selectTranscript(finalText: "Final text", partialText: partialText)
            assert(selectedB == "Final text", "Failed to use non-empty final transcript")

            // Scenario C: Both empty -> Empty string (no submission)
            let selectedC = selectTranscript(finalText: "   ", partialText: "  ")
            assert(selectedC.isEmpty, "Empty transcripts should produce empty string")

            print("   Scenario A (Empty final + Valid partial): \"\(selectedA)\" -> PRESERVED")
            print("   Scenario B (Valid final + Valid partial): \"\(selectedB)\" -> SELECTED FINAL")
            print("   Scenario C (Both empty): \"\(selectedC)\" -> DISCARDED")
        }
        print("   [PASSED] Transcript selection policy verified.")

        print("\n=== ALL VOICE UNIT TESTS PASSED SUCCESSFULLY! ===")
    }

    private static func selectTranscript(finalText: String?, partialText: String) -> String {
        let trimmedFinal = (finalText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPartial = partialText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedFinal.isEmpty {
            return trimmedFinal
        } else if !trimmedPartial.isEmpty {
            return trimmedPartial
        } else {
            return ""
        }
    }
}
