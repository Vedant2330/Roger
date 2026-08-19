import Foundation
import RogerCore

@main
struct ResponseComposerTests {
    static func main() async {
        print("=== Roger Phase H ResponseComposer Unit Tests & Output Polish Audit ===")

        testRogerResponseConstruction()
        testTaskStartComposition()
        testTaskCompletionComposition()
        testTaskFailureComposition()
        testCancellationComposition()
        testStatusComposition()
        testSocialAcknowledgementComposition()
        testGeneralConversationComposition()
        testClarificationComposition()
        testConfirmationComposition()
        testPermissionComposition()
        testOmniRouteDegradedResponse()
        testSpokenVsDisplayDistinction()
        testShouldSpeakShouldDisplayFlags()
        testResponseTypeCorrectness()
        testGenerationIdProtection()
        testNoInternalTaskIDsExposed()
        testNoHermesSessionIDsExposed()
        testNoRawCredentialsExposed()
        testComposerIsPureFormatter()

        // Presentation Polish & Formatting Audits
        testMarkdownHeadingNormalization()
        testBoldMarkdownNormalization()
        testItalicMarkdownNormalization()
        testBulletListNormalization()
        testNumberedListNormalization()
        testCodeFenceRemoval()
        testMarkdownFreeDisplayOutput()
        testMarkdownFreeSpokenOutput()
        testAbsoluteFilesystemPathSanitization()
        testGenerationIDSanitization()
        testAPIKeySanitization()
        testBearerTokenSanitization()
        testStackTraceSanitization()
        testLongStructuredTaskResult()
        testRealWorldMarkdownScreenshotResult()
        testDeletionResponseFormatting()

        print("\nAll presentation & sanitization tests PASSED successfully!")
    }

    private static func testRogerResponseConstruction() {
        print("1. Testing RogerResponse construction...")
        let genID = UUID()
        let resp = RogerResponse(
            spokenText: "Hello, sir.",
            displayText: "Hello",
            responseType: .conversational,
            shouldSpeak: true,
            shouldDisplay: true,
            followUpContext: nil,
            generationID: genID
        )
        assert(resp.spokenText == "Hello, sir.")
        assert(resp.displayText == "Hello")
        assert(resp.responseType == .conversational)
        assert(resp.shouldSpeak == true)
        assert(resp.shouldDisplay == true)
        assert(resp.generationID == genID)
    }

    private static func testTaskStartComposition() {
        print("2. Testing Task start composition...")
        let resp = ResponseComposer.compose(input: .taskStarted(request: "Create folder", snapshot: nil))
        assert(resp.responseType == .taskStarted)
        assert(resp.spokenText.contains("On it, sir"))
        assert(resp.displayText.contains("On it, sir"))
    }

    private static func testTaskCompletionComposition() {
        print("3. Testing Task completion composition...")
        let resp = ResponseComposer.compose(input: .taskCompleted(resultText: "Created Robotics folder on Desktop", snapshot: nil))
        assert(resp.responseType == .taskCompleted)
        assert(resp.spokenText.contains("Done, sir"))
        assert(resp.displayText.contains("Created Robotics folder on Desktop"))
    }

    private static func testTaskFailureComposition() {
        print("4. Testing Task failure composition...")
        let resp = ResponseComposer.compose(input: .taskFailed(errorText: "Permission denied", snapshot: nil))
        assert(resp.responseType == .taskFailed)
        assert(resp.spokenText.contains("I couldn't complete that, sir"))
        assert(resp.displayText.contains("Permission denied"))
    }

    private static func testCancellationComposition() {
        print("5. Testing Cancellation composition...")
        let resp = ResponseComposer.compose(input: .taskCancelled(snapshot: nil))
        assert(resp.responseType == .taskCancelled)
        assert(resp.spokenText == "Stopping now, sir.")
        assert(resp.displayText == "Stopping now, sir.")
    }

    private static func testStatusComposition() {
        print("6. Testing Status composition...")
        let respIdle = ResponseComposer.compose(input: .status(snapshot: nil))
        assert(respIdle.responseType == .status)
        assert(respIdle.spokenText.contains("not working on anything right now"))
    }

    private static func testSocialAcknowledgementComposition() {
        print("7. Testing Social acknowledgement composition...")
        let respThanks = ResponseComposer.compose(input: .socialAcknowledgement(userText: "Thanks Roger", snapshot: nil))
        assert(respThanks.responseType == .acknowledgement)
        assert(respThanks.spokenText == "You're welcome, sir.")

        let respGreat = ResponseComposer.compose(input: .socialAcknowledgement(userText: "Great Roger", snapshot: nil))
        assert(respGreat.spokenText == "Glad to help, sir.")
    }

    private static func testGeneralConversationComposition() {
        print("8. Testing General conversation composition...")
        let resp = ResponseComposer.compose(input: .generalConversation(text: "PostgreSQL is a relational database system.", snapshot: nil))
        assert(resp.responseType == .conversational)
        assert(resp.spokenText == "PostgreSQL is a relational database system.")
        assert(resp.displayText == "PostgreSQL is a relational database system.")
    }

    private static func testClarificationComposition() {
        print("9. Testing Clarification composition...")
        let resp = ResponseComposer.compose(input: .clarificationPrompt(prompt: "Which folder should I use?", snapshot: nil))
        assert(resp.responseType == .clarification)
        assert(resp.spokenText.contains("Which folder should I use"))
        assert(resp.spokenText.contains("sir"))
    }

    private static func testConfirmationComposition() {
        print("10. Testing Confirmation composition...")
        let prompt = "This action will delete 5 files. Do you want me to continue?"
        let resp = ResponseComposer.compose(input: .confirmationPrompt(prompt: prompt, snapshot: nil))
        assert(resp.responseType == .confirmation)
        assert(resp.spokenText == prompt)
        assert(resp.displayText == prompt)
    }

    private static func testPermissionComposition() {
        print("11. Testing Permission composition...")
        let resp = ResponseComposer.compose(input: .permissionRequired(description: "Desktop access", snapshot: nil))
        assert(resp.responseType == .permission)
        assert(resp.spokenText.contains("waiting for permission"))
        assert(resp.displayText.contains("Desktop access"))
    }

    private static func testOmniRouteDegradedResponse() {
        print("12. Testing OmniRoute degraded response...")
        let resp = ResponseComposer.compose(input: .degradedService(errorReason: "Timeout", snapshot: nil))
        assert(resp.responseType == .degradedService)
        assert(resp.spokenText.contains("couldn't reach my conversational engine"))
        assert(resp.spokenText.contains("safety controls remain active"))
    }

    private static func testSpokenVsDisplayDistinction() {
        print("13. Testing spokenText vs displayText distinction...")
        let resp = ResponseComposer.compose(input: .permissionRequired(description: "Desktop folder access", snapshot: nil))
        assert(resp.spokenText != resp.displayText)
        assert(resp.spokenText == "I'm waiting for permission to access that location, sir.")
        assert(resp.displayText == "Permission required: Desktop folder access")
    }

    private static func testShouldSpeakShouldDisplayFlags() {
        print("14. Testing shouldSpeak and shouldDisplay flags...")
        let resp = ResponseComposer.compose(
            input: .generalConversation(text: "Silent background update", snapshot: nil),
            shouldSpeak: false,
            shouldDisplay: true
        )
        assert(resp.shouldSpeak == false)
        assert(resp.shouldDisplay == true)
    }

    private static func testResponseTypeCorrectness() {
        print("15. Testing response type correctness...")
        let resp1 = ResponseComposer.compose(input: .taskCancelled(snapshot: nil))
        assert(resp1.responseType == .taskCancelled)

        let resp2 = ResponseComposer.compose(input: .error(message: "Failed", snapshot: nil))
        assert(resp2.responseType == .error)
    }

    private static func testGenerationIdProtection() {
        print("16. Testing generation ID protection...")
        let genID = UUID()
        let resp = ResponseComposer.compose(input: .taskCancelled(snapshot: nil), generationID: genID)
        assert(resp.generationID == genID)
    }

    private static func testNoInternalTaskIDsExposed() {
        print("17. Testing no internal task IDs exposed...")
        let rawText = "Task 550e8400-e29b-41d4-a716-446655440000 completed successfully."
        let resp = ResponseComposer.compose(input: .taskCompleted(resultText: rawText, snapshot: nil))
        assert(!resp.spokenText.contains("550e8400"))
    }

    private static func testNoHermesSessionIDsExposed() {
        print("18. Testing no Hermes session IDs exposed...")
        let rawText = "session_id: hermes-session-12345\nCreated file main.swift"
        let sanitized = ResponseComposer.sanitize(rawText)
        assert(!sanitized.contains("session_id:"))
        assert(!sanitized.contains("hermes-session-12345"))
        assert(sanitized.contains("Created file main.swift"))
    }

    private static func testNoRawCredentialsExposed() {
        print("19. Testing no raw credentials exposed...")
        let rawText = "API key sk-123456789012345678901234567890 Bearer eyJhbGciOiJIUzI1NiJ9"
        let sanitized = ResponseComposer.sanitize(rawText)
        assert(!sanitized.contains("sk-123456789012345678901234567890"))
        assert(!sanitized.contains("eyJhbGciOiJIUzI1NiJ9"))
    }

    private static func testComposerIsPureFormatter() {
        print("20. Testing composer is pure formatter...")
        let start = Date()
        let resp = ResponseComposer.compose(input: .generalConversation(text: "Hello", snapshot: nil))
        let duration = Date().timeIntervalSince(start)
        assert(duration < 0.01, "Response composition must be instantaneous")
        assert(!resp.spokenText.isEmpty)
    }

    private static func testMarkdownHeadingNormalization() {
        print("21. Testing Markdown heading normalization...")
        let raw = "### 1. Screenshots Folder\n## Subheading\n# Main Title"
        let display = ResponseComposer.formatDisplay(raw)
        assert(!display.contains("###"))
        assert(!display.contains("##"))
        assert(!display.contains("# "))
        assert(display.contains("Screenshots Folder"))
    }

    private static func testBoldMarkdownNormalization() {
        print("22. Testing bold Markdown normalization...")
        let raw = "Organized **11 loose screenshots** into **monthly folders**."
        let display = ResponseComposer.formatDisplay(raw)
        let spoken = ResponseComposer.formatSpoken(raw)
        assert(!display.contains("**"))
        assert(display.contains("11 loose screenshots"))
        assert(!spoken.contains("**"))
        assert(spoken.contains("11 loose screenshots"))
    }

    private static func testItalicMarkdownNormalization() {
        print("23. Testing italic Markdown normalization...")
        let raw = "Moving *Robotics* and _Archives_ directories."
        let display = ResponseComposer.formatDisplay(raw)
        let spoken = ResponseComposer.formatSpoken(raw)
        assert(!display.contains("*Robotics*"))
        assert(display.contains("Robotics"))
        assert(!spoken.contains("*Robotics*"))
    }

    private static func testBulletListNormalization() {
        print("24. Testing bullet list normalization...")
        let raw = "- Organized Screenshots\n* Created folders"
        let display = ResponseComposer.formatDisplay(raw)
        let spoken = ResponseComposer.formatSpoken(raw)
        assert(display.contains("• Organized Screenshots"))
        assert(display.contains("• Created folders"))
        assert(!spoken.contains("•"))
        assert(!spoken.contains("- "))
    }

    private static func testNumberedListNormalization() {
        print("25. Testing numbered list normalization...")
        let raw = "1. Item one\n2. Item two"
        let display = ResponseComposer.formatDisplay(raw)
        let spoken = ResponseComposer.formatSpoken(raw)
        assert(display.contains("1. Item one"))
        assert(!spoken.contains("1. "))
    }

    private static func testCodeFenceRemoval() {
        print("26. Testing code fence removal...")
        let raw = "```swift\nlet x = 10\n```"
        let display = ResponseComposer.formatDisplay(raw)
        let spoken = ResponseComposer.formatSpoken(raw)
        assert(!display.contains("```"))
        assert(!spoken.contains("```"))
    }

    private static func testMarkdownFreeDisplayOutput() {
        print("27. Testing Markdown-free display output...")
        let raw = "### Title\n- **Bold Item**"
        let display = ResponseComposer.formatDisplay(raw)
        assert(!display.contains("###"))
        assert(!display.contains("**"))
    }

    private static func testMarkdownFreeSpokenOutput() {
        print("28. Testing Markdown-free spoken output...")
        let raw = "### Title\n- **Bold Item**"
        let spoken = ResponseComposer.formatSpoken(raw)
        assert(!spoken.contains("###"))
        assert(!spoken.contains("**"))
        assert(!spoken.contains("- "))
    }

    private static func testAbsoluteFilesystemPathSanitization() {
        print("29. Testing absolute filesystem path sanitization...")
        let raw = "Deleted /Volumes/Vedant/vedantsecondary/Desktop/Vedant folder."
        let sanitized = ResponseComposer.sanitize(raw)
        assert(sanitized.contains("Vedant"))
        assert(!sanitized.contains("/Volumes/"))
    }

    private static func testGenerationIDSanitization() {
        print("30. Testing generationID sanitization...")
        let raw = "generation_id: 11111111-2222-3333-4444-555555555555"
        let sanitized = ResponseComposer.sanitize(raw)
        assert(!sanitized.contains("generation_id:"))
        assert(!sanitized.contains("11111111"))
    }

    private static func testAPIKeySanitization() {
        print("31. Testing API key sanitization...")
        let raw = "Key: sk-123456789012345678901234567890"
        let sanitized = ResponseComposer.sanitize(raw)
        assert(!sanitized.contains("sk-123456789012345678901234567890"))
        assert(sanitized.contains("[REDACTED_KEY]"))
    }

    private static func testBearerTokenSanitization() {
        print("32. Testing bearer token sanitization...")
        let raw = "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9"
        let sanitized = ResponseComposer.sanitize(raw)
        assert(!sanitized.contains("eyJhbGciOiJIUzI1NiJ9"))
        assert(sanitized.contains("[REDACTED_TOKEN]"))
    }

    private static func testStackTraceSanitization() {
        print("33. Testing stack trace sanitization...")
        let raw = "Fatal error: URLSession error -1001 backtrace SIGSEGV"
        let clean = ResponseComposer.sanitizeError(raw)
        assert(!clean.contains("SIGSEGV"))
        assert(!clean.contains("URLSession"))
        assert(clean == "I ran into a problem while completing that task, sir.")
    }

    private static func testLongStructuredTaskResult() {
        print("34. Testing long structured task result...")
        let raw = "Organized Screenshots and Vedant secondary directories. Moved 11 loose screenshot files into 2026-08. Current folders: 2026-05, 2026-06, 2026-07, 2026-08."
        let resp = ResponseComposer.compose(input: .taskCompleted(resultText: raw, snapshot: nil))
        assert(resp.spokenText.contains("Done, sir."))
        assert(!resp.spokenText.isEmpty)
        assert(resp.displayText.contains("Screenshots"))
    }

    private static func testRealWorldMarkdownScreenshotResult() {
        print("35. Testing real-world Markdown screenshot result...")
        let raw = """
        ### 1. Screenshots Folder

        - **Organized Loose Screenshots:** Moved 11 loose screenshot files
        - **Current Structure:** All screenshots are now organized into monthly folders (`2026-05`, `2026-06`, `2026-07`, `2026-08`)
        """
        let resp = ResponseComposer.compose(input: .taskCompleted(resultText: raw, snapshot: nil))
        assert(!resp.displayText.contains("###"), "Display MUST NOT contain Markdown heading")
        assert(!resp.displayText.contains("**"), "Display MUST NOT contain Markdown bold")
        assert(!resp.spokenText.contains("###"), "Spoken MUST NOT contain Markdown heading")
        assert(!resp.spokenText.contains("**"), "Spoken MUST NOT contain Markdown bold")
        assert(!resp.spokenText.contains("•"), "Spoken MUST NOT contain bullet symbol")
        assert(resp.spokenText.contains("Done, sir."), "Spoken MUST include natural Roger completion prefix")
    }

    private static func testDeletionResponseFormatting() {
        print("36. Testing deletion response formatting and Roger completion voice...")

        let resp1 = ResponseComposer.compose(input: .taskCompleted(resultText: "Deleted 'Vedant' from Desktop", snapshot: nil))
        assert(resp1.displayText == "Done, sir. I deleted the Vedant folder from your Desktop.", "Display must be formatted cleanly with Done, sir prefix: got \(resp1.displayText)")
        assert(resp1.spokenText == "Done, sir. I deleted the Vedant folder from your Desktop.", "Spoken must be formatted cleanly with Done, sir prefix: got \(resp1.spokenText)")

        let resp2 = ResponseComposer.compose(input: .taskCompleted(resultText: "I deleted the Vedant.", snapshot: nil))
        assert(resp2.displayText.contains("Done, sir. I deleted the Vedant folder"), "Display must prepend Done, sir prefix and attach folder itemKind: got \(resp2.displayText)")
        assert(resp2.spokenText.contains("Done, sir. I deleted the Vedant folder"), "Spoken must prepend Done, sir prefix and attach folder itemKind: got \(resp2.spokenText)")
    }
}
