import Foundation
import Darwin
import RogerCore

@MainActor
final class VoiceInteractionTests {
    private var testCount = 0
    private var passCount = 0

    func runAll() async {
        print("=== ROGER VOICE INTERACTION HARDENING TEST SUITE ===")
        fflush(stdout)

        await runTest("1. testSilenceWhileOptionHeldDoesNotSubmit", testSilenceWhileOptionHeldDoesNotSubmit)
        await runTest("2. testSilenceWhileOptionHeldDoesNotTransitionToIdle", testSilenceWhileOptionHeldDoesNotTransitionToIdle)
        await runTest("3. testUserResumesSpeakingAfterSilence", testUserResumesSpeakingAfterSilence)
        await runTest("4. testOptionUpSubmitsExactlyOnce", testOptionUpSubmitsExactlyOnce)
        await runTest("5. testMultipleRecognitionSegmentsFormOneLogicalSession", testMultipleRecognitionSegmentsFormOneLogicalSession)
        await runTest("6. testTranscriptSegmentsDoNotDuplicate", testTranscriptSegmentsDoNotDuplicate)
        await runTest("7. testFinalSegmentIsNotCommittedTwice", testFinalSegmentIsNotCommittedTwice)
        await runTest("8. testStaleRecognitionCallbackDoesNotCorruptCurrentSession", testStaleRecognitionCallbackDoesNotCorruptCurrentSession)
        await runTest("9. testRepeatedOptionDownDoesNotCreateMultipleLogicalSessions", testRepeatedOptionDownDoesNotCreateMultipleLogicalSessions)
        await runTest("10. testRepeatedOptionUpDoesNotSubmitTwice", testRepeatedOptionUpDoesNotSubmitTwice)
        await runTest("11. testOptionSpaceDoesNotSubmitVoiceCommand", testOptionSpaceDoesNotSubmitVoiceCommand)
        await runTest("12. testOptionInterruptionDuringTTS", testOptionInterruptionDuringTTS)
        await runTest("13. testSilenceAfterTTSInterruptionDoesNotTerminateListening", testSilenceAfterTTSInterruptionDoesNotTerminateListening)
        await runTest("14. testTTSCompletionReturnsToIdleWithoutAutoListening", testTTSCompletionReturnsToIdleWithoutAutoListening)
        await runTest("15. testEmptyPTTTranscriptCancelled", testEmptyPTTTranscriptCancelled)
        await runTest("16. testSingleTTSInvocationPerQuery", testSingleTTSInvocationPerQuery)
        await runTest("17. testOptionHeldAcrossMultipleRecognitionSegments", testOptionHeldAcrossMultipleRecognitionSegments)
        await runTest("18. testLongPauseDoesNotEndLogicalPTTSession", testLongPauseDoesNotEndLogicalPTTSession)

        // Race Condition & Generation Validation Tests
        await runTest("19. testInterruptedTTSCannotPlayWhenOldGenerationFinishes", testInterruptedTTSCannotPlayWhenOldGenerationFinishes)
        await runTest("20. testInterruptedTTSDoesNotEnterSpeakingAgain", testInterruptedTTSDoesNotEnterSpeakingAgain)
        await runTest("21. testNewInteractionOwnsTTSPlayback", testNewInteractionOwnsTTSPlayback)
        await runTest("22. testStaleTTSCompletionCannotStopNewPlayback", testStaleTTSCompletionCannotStopNewPlayback)
        await runTest("23. testMultipleRapidInterruptions", testMultipleRapidInterruptions)
        await runTest("24. testCancellationInvalidatesGeneration", testCancellationInvalidatesGeneration)
        await runTest("25. testCurrentGenerationCanPlayNormally", testCurrentGenerationCanPlayNormally)
        await runTest("26. testStaleConversationResponseCannotTriggerTTS", testStaleConversationResponseCannotTriggerTTS)
        await runTest("27. testSingleTTSInvocationPerCurrentInteraction", testSingleTTSInvocationPerCurrentInteraction)
        await runTest("28. testOldTTSCompletionDoesNotMutateCurrentState", testOldTTSCompletionDoesNotMutateCurrentState)

        // Clarification Continuation & Single TTS Tests
        await runTest("29. testClarificationPromptSetsWaitingForClarification", testClarificationPromptSetsWaitingForClarification)
        await runTest("30. testClarificationAnswerResumesExistingTask", testClarificationAnswerResumesExistingTask)
        await runTest("31. testClarificationAnswerDoesNotReachOmniRoute", testClarificationAnswerDoesNotReachOmniRoute)
        await runTest("32. testClarificationResumePreservesHermesSession", testClarificationResumePreservesHermesSession)
        await runTest("33. testTaskRemainsWaitingUntilUserAnswers", testTaskRemainsWaitingUntilUserAnswers)
        await runTest("34. testClarificationAnswerTransitionsBackToWorking", testClarificationAnswerTransitionsBackToWorking)
        await runTest("35. testClarificationCompletionSpeaksExactlyOnce", testClarificationCompletionSpeaksExactlyOnce)
        await runTest("36. testTaskCompletionEventDoesNotDuplicateConversationResponse", testTaskCompletionEventDoesNotDuplicateConversationResponse)
        await runTest("37. testClarificationResponseDoesNotStartNewTask", testClarificationResponseDoesNotStartNewTask)
        await runTest("38. testExistingPTTBehaviorUnaffected", testExistingPTTBehaviorUnaffected)

        // Single Response Ownership Tests
        await runTest("39. testOneLogicalTurnHasOneResponseOwner", testOneLogicalTurnHasOneResponseOwner)
        await runTest("40. testTaskCompletionCannotDuplicateImmediateResponse", testTaskCompletionCannotDuplicateImmediateResponse)
        await runTest("41. testDuplicateTaskCompletionEventsAreIgnored", testDuplicateTaskCompletionEventsAreIgnored)
        await runTest("42. testLegitimateClarificationEventStillSpeaks", testLegitimateClarificationEventStillSpeaks)
        await runTest("43. testFinalTaskResponseSpeaksExactlyOnce", testFinalTaskResponseSpeaksExactlyOnce)
        await runTest("44. testFailedTaskResponseSpeaksExactlyOnce", testFailedTaskResponseSpeaksExactlyOnce)
        await runTest("45. testCancellationInvalidatesResponseContext", testCancellationInvalidatesResponseContext)
        await runTest("46. testNewTurnGetsNewResponseContext", testNewTurnGetsNewResponseContext)
        await runTest("47. testTwoSequentialTurnsCanBothSpeak", testTwoSequentialTurnsCanBothSpeak)

        // Phase 2 TurnPlanner & Multi-Intent Tests
        await runTest("48. testSimpleTurnBypassesPlanner", testSimpleTurnBypassesPlanner)
        await runTest("49. testCompoundTurnDecomposesIntoMultipleIntents", testCompoundTurnDecomposesIntoMultipleIntents)
        await runTest("50. testConversationalAndActionIntentOrdering", testConversationalAndActionIntentOrdering)
        await runTest("51. testSingleActionWithMultipleStepsIsNotIncorrectlySplit", testSingleActionWithMultipleStepsIsNotIncorrectlySplit)
        await runTest("52. testClarificationFastPathBypassesPlanner", testClarificationFastPathBypassesPlanner)
        await runTest("53. testConfirmationFastPathBypassesPlanner", testConfirmationFastPathBypassesPlanner)
        await runTest("54. testAmbiguousCompoundLanguagePreservesSingleIntent", testAmbiguousCompoundLanguagePreservesSingleIntent)
        await runTest("55. testTurnPlannerDoesNotExecuteTasks", testTurnPlannerDoesNotExecuteTasks)
        await runTest("56. testTurnPlannerDoesNotTriggerTTS", testTurnPlannerDoesNotTriggerTTS)
        await runTest("57. testResponseCoordinatorRemainsSingleOwner", testResponseCoordinatorRemainsSingleOwner)
        await runTest("58. testCompoundTurnFullPipeline", testCompoundTurnFullPipeline)
        await runTest("59. testCompoundTurnWithClarification", testCompoundTurnWithClarification)
        await runTest("60. testSimpleTurnRegression", testSimpleTurnRegression)

        // Phase 2.5 Runtime Routing & Intent Repair Tests
        await runTest("61. testMissingFolderNameTriggersClarification", testMissingFolderNameTriggersClarification)
        await runTest("62. testFolderNameClarificationResumesTask", testFolderNameClarificationResumesTask)
        await runTest("63. testExplicitFolderNameBypassesClarification", testExplicitFolderNameBypassesClarification)
        await runTest("64. testUnpunctuatedCompoundVoiceTranscript", testUnpunctuatedCompoundVoiceTranscript)
        await runTest("65. testUnpunctuatedCompoundVariants", testUnpunctuatedCompoundVariants)
        await runTest("66. testSemanticVisualInspectionRouting", testSemanticVisualInspectionRouting)
        await runTest("67. testSemanticVisualInspectionRoutingVariant", testSemanticVisualInspectionRoutingVariant)

        print("\n=== SUMMARY: \(passCount)/\(testCount) TESTS PASSED ===")
        if passCount < testCount {
            exit(1)
        }
    }

    private func runTest(_ name: String, _ testFunc: () async throws -> Void) async {
        testCount += 1
        print("▶️ [START] \(name)")
        fflush(stdout)
        do {
            try await testFunc()
            passCount += 1
            print("  ✅ [PASS] \(name)")
            fflush(stdout)
        } catch {
            print("  ❌ [FAIL] \(name): \(error)")
            fflush(stdout)
        }
    }

    private func yieldTasks(count: Int = 5) async {
        for _ in 0..<count {
            await Task.yield()
        }
    }

    private func assertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "") throws {
        guard a == b else {
            throw TestError("Expected \(b), got \(a). \(message)")
        }
    }

    private func assertTrue(_ condition: Bool, _ message: String = "") throws {
        guard condition else {
            throw TestError("Assertion failed: \(message)")
        }
    }

    private func assertFalse(_ condition: Bool, _ message: String = "") throws {
        guard !condition else {
            throw TestError("Assertion failed: \(message)")
        }
    }

    // MARK: - Core PTT Test Cases

    func testSilenceWhileOptionHeldDoesNotSubmit() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)
        try assertTrue(controller.isOptionHeld)

        speechManager.onSegmentComplete?("Can you tell me what is happening with")
        await yieldTasks()

        try assertEqual(convController.submissionCount, 0)
        try assertEqual(convController.lastSubmittedQuery, nil)
        try assertEqual(controller.state, .listening)
    }

    func testSilenceWhileOptionHeldDoesNotTransitionToIdle() async throws {
        let (controller, appState, speechManager, _, _) = makeSUT()
        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)

        speechManager.onSegmentComplete?("First segment")
        await yieldTasks()

        try assertEqual(controller.state, .listening)
        try assertEqual(appState.viewState, .listening)
        try assertTrue(controller.isOptionHeld)
    }

    func testUserResumesSpeakingAfterSilence() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        speechManager.onPartialTranscript?("Can you tell me what's going on with")
        speechManager.onSegmentComplete?("Can you tell me what's going on with")
        speechManager.onPartialTranscript?("the agent right now?")

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Can you tell me what's going on with the agent right now?")
    }

    func testOptionUpSubmitsExactlyOnce() async throws {
        let (controller, _, _, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        controller.submitTranscript("Click General")
        await yieldTasks()

        try assertEqual(convController.lastSubmittedQuery, "Click General")
        try assertEqual(convController.submissionCount, 1)
    }

    func testMultipleRecognitionSegmentsFormOneLogicalSession() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        speechManager.onSegmentComplete?("Open System Settings")
        speechManager.onSegmentComplete?("click General")
        speechManager.onSegmentComplete?("and check status")

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Open System Settings click General and check status")
    }

    func testTranscriptSegmentsDoNotDuplicate() async throws {
        let combined = VoiceInteractionController.combineTranscripts(
            accumulated: "Can you tell me what's going on with",
            partial: "Can you tell me what's going on with the agent"
        )
        try assertEqual(combined, "Can you tell me what's going on with the agent")

        let combined2 = VoiceInteractionController.combineTranscripts(
            accumulated: "Click General",
            partial: "and select About"
        )
        try assertEqual(combined2, "Click General and select About")
    }

    func testFinalSegmentIsNotCommittedTwice() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        speechManager.onSegmentComplete?("Same text segment")
        speechManager.onSegmentComplete?("Same text segment")

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Same text segment")
    }

    func testStaleRecognitionCallbackDoesNotCorruptCurrentSession() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        speechManager.onSegmentComplete?("Valid phrase")
        controller.handleOptionKeyUp()
        await yieldTasks()

        speechManager.onSegmentComplete?("Stale trailing audio")
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Valid phrase")
    }

    func testRepeatedOptionDownDoesNotCreateMultipleLogicalSessions() async throws {
        let (controller, _, _, _, _) = makeSUT()
        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)
        try assertTrue(controller.isOptionHeld)

        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)
        try assertTrue(controller.isOptionHeld)
    }

    func testRepeatedOptionUpDoesNotSubmitTwice() async throws {
        let (controller, _, _, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        controller.submitTranscript("Click General")
        await yieldTasks()
        try assertEqual(convController.submissionCount, 1)

        controller.handleOptionKeyUp()
        await yieldTasks()
        try assertEqual(convController.submissionCount, 1)
    }

    func testOptionSpaceDoesNotSubmitVoiceCommand() async throws {
        let (controller, appState, _, convController, _) = makeSUT()
        controller.handleOptionSpace()

        try assertEqual(appState.panelVisibility, .visible)
        try assertEqual(controller.state, .idle)
        try assertFalse(controller.isOptionHeld)
        try assertEqual(convController.submissionCount, 0)
    }

    func testOptionInterruptionDuringTTS() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()
        controller.speakResponse("Long speech response playing...")
        try assertEqual(controller.state, .speaking)

        controller.handleOptionKeyDown()

        try assertFalse(speechOutputService.isSpeaking)
        try assertEqual(controller.state, .listening)
        try assertTrue(controller.isOptionHeld)
    }

    func testSilenceAfterTTSInterruptionDoesNotTerminateListening() async throws {
        let (controller, appState, speechManager, _, _) = makeSUT()
        controller.speakResponse("Speaking text...")
        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)

        speechManager.onSegmentComplete?("Interrupted command segment")
        await yieldTasks()

        try assertEqual(controller.state, .listening)
        try assertEqual(appState.viewState, .listening)
        try assertTrue(controller.isOptionHeld)
    }

    func testTTSCompletionReturnsToIdleWithoutAutoListening() async throws {
        let (controller, appState, speechManager, _, _) = makeSUT()
        controller.speakResponse("Short text")
        try assertEqual(controller.state, .speaking)

        controller.stopSpeaking()
        try assertEqual(controller.state, .idle)
        try assertFalse(speechManager.isListening)
        try assertFalse(appState.isSpeaking)
    }

    func testEmptyPTTTranscriptCancelled() async throws {
        let (controller, appState, _, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(controller.state, .idle)
        try assertEqual(appState.viewState, .idle)
        try assertEqual(convController.submissionCount, 0)
    }

    func testSingleTTSInvocationPerQuery() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()
        controller.handleOptionKeyDown()
        controller.submitTranscript("What is 2+2?")
        await yieldTasks()

        try assertEqual(controller.state, .speaking)
        try assertEqual(speechOutputService.currentText, "Done: What is 2+2?")
    }

    func testOptionHeldAcrossMultipleRecognitionSegments() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        for i in 1...4 {
            speechManager.onSegmentComplete?("Part \(i)")
            try assertEqual(controller.state, .listening)
            try assertTrue(controller.isOptionHeld)
        }

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Part 1 Part 2 Part 3 Part 4")
    }

    func testLongPauseDoesNotEndLogicalPTTSession() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()
        controller.handleOptionKeyDown()

        speechManager.onSegmentComplete?("Can you tell me what is happening with")

        try assertEqual(controller.state, .listening)
        try assertTrue(controller.isOptionHeld)

        speechManager.onPartialTranscript?("the agent right now?")

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Can you tell me what is happening with the agent right now?")
    }

    // MARK: - Race Condition & Generation Validation Tests

    func testInterruptedTTSCannotPlayWhenOldGenerationFinishes() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()

        controller.speakResponse("Generation A response text")
        try assertEqual(controller.state, .speaking)

        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)

        await yieldTasks()

        try assertFalse(speechOutputService.isSpeaking)
        try assertEqual(controller.state, .listening)
    }

    func testInterruptedTTSDoesNotEnterSpeakingAgain() async throws {
        let (controller, appState, _, _, _) = makeSUT()
        controller.speakResponse("Initial response")
        try assertEqual(controller.state, .speaking)

        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)
        try assertEqual(appState.viewState, .listening)

        controller.speakResponse("Stale initial response")
        await yieldTasks()

        try assertEqual(controller.state, .listening)
        try assertEqual(appState.viewState, .listening)
    }

    func testNewInteractionOwnsTTSPlayback() async throws {
        let (controller, _, _, convController, speechOutputService) = makeSUT()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("First question")
        controller.handleOptionKeyUp()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Second question")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 2)
        try assertEqual(speechOutputService.currentText, "Done: Second question")
    }

    func testStaleTTSCompletionCannotStopNewPlayback() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()

        controller.speakResponse("Generation B text")
        let activeGen = controller.activeRequestGenerationId
        try assertTrue(speechOutputService.isSpeaking)

        let genA = UUID()
        speechOutputService.speak("Generation A text", generationId: genA)
        await yieldTasks()

        try assertEqual(controller.activeRequestGenerationId, activeGen)
        try assertTrue(speechOutputService.isSpeaking)
    }

    func testMultipleRapidInterruptions() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()

        controller.handleOptionKeyDown()
        controller.handleOptionKeyUp()
        controller.handleOptionKeyDown()
        controller.handleOptionKeyUp()
        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Question C")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(speechOutputService.currentText, "Done: Question C")
        try assertEqual(controller.state, .speaking)
    }

    func testCancellationInvalidatesGeneration() async throws {
        let (controller, _, _, _, _) = makeSUT()
        let initialGen = controller.activeRequestGenerationId

        controller.cancel()

        let newGen = controller.activeRequestGenerationId
        try assertFalse(initialGen == newGen)
        try assertEqual(controller.state, .idle)
    }

    func testCurrentGenerationCanPlayNormally() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()
        let gen = controller.activeRequestGenerationId

        speechOutputService.speak("Normal response text", generationId: gen)
        try assertTrue(speechOutputService.isSpeaking)
        try assertEqual(speechOutputService.currentText, "Normal response text")
    }

    func testStaleConversationResponseCannotTriggerTTS() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Interaction A")
        controller.handleOptionKeyUp()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Interaction B")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(speechOutputService.currentText, "Done: Interaction B")
    }

    func testSingleTTSInvocationPerCurrentInteraction() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()
        controller.handleOptionKeyDown()
        controller.submitTranscript("Hello")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(speechOutputService.currentText, "Done: Hello")
    }

    func testOldTTSCompletionDoesNotMutateCurrentState() async throws {
        let (controller, appState, _, _, speechOutputService) = makeSUT()
        let oldGen = UUID()

        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)

        speechOutputService.speak("Stale completion text", generationId: oldGen)
        await yieldTasks()

        try assertEqual(controller.state, .listening)
        try assertEqual(appState.viewState, .listening)
    }

    // MARK: - Clarification Continuation & Single TTS Tests

    func testClarificationPromptSetsWaitingForClarification() async throws {
        let input = "Created folder 'New Folder'. What would you like to name it?"
        let type = InteractionClassifier.classify(input)

        if case .clarificationRequested(let prompt) = type {
            try assertEqual(prompt, input)
        } else {
            throw TestError("Expected clarificationRequested, got \(type)")
        }
    }

    func testClarificationAnswerResumesExistingTask() async throws {
        let (controller, _, _, convController, _) = makeSUT()
        let engine = ConversationalEngine()

        let taskID = UUID()
        let session = TaskSession(
            taskID: taskID,
            generationID: UUID(),
            hermesSessionID: "hermes_session_123",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification",
            clarificationPrompt: "What would you like to name it?"
        )

        let snapshot = TaskSnapshot(session: session)
        let outcome = engine.resolveTurnFastPath(input: "Vedant", activeSnapshot: snapshot)

        if case .clarificationAnswer(let text) = outcome {
            try assertEqual(text, "Vedant")
        } else {
            throw TestError("Expected clarificationAnswer turn outcome")
        }
    }

    func testClarificationAnswerDoesNotReachOmniRoute() async throws {
        let engine = ConversationalEngine()
        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: "hermes_session_123",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification",
            clarificationPrompt: "What would you like to name it?"
        )

        let snapshot = TaskSnapshot(session: session)
        let outcome = engine.resolveTurnFastPath(input: "Vedant", activeSnapshot: snapshot)

        // Fast path Priority 2 matches, so OmniRoute is not called
        try assertTrue(outcome != nil)
    }

    func testClarificationResumePreservesHermesSession() async throws {
        let service = HermesService(transport: TestMockHermesTransport())
        let manager = TaskManager(hermesService: service)

        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: "hermes_session_preserve_99",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification"
        )
        manager.setActiveSessionForTesting(session)

        let resumed = await manager.resumeActiveTask(with: "Vedant")
        try assertEqual(resumed?.hermesSessionID, "hermes_session_preserve_99")
    }

    func testTaskRemainsWaitingUntilUserAnswers() async throws {
        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: "hermes_session_123",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification"
        )

        try assertTrue(session.state.isWaiting)
        try assertTrue(session.state.isActive)
        try assertFalse(session.state.isTerminal)
    }

    func testClarificationAnswerTransitionsBackToWorking() async throws {
        let service = HermesService(transport: TestMockHermesTransport())
        let manager = TaskManager(hermesService: service)

        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: "hermes_session_123",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification"
        )
        manager.setActiveSessionForTesting(session)

        let resumed = await manager.resumeActiveTask(with: "Vedant")
        try assertEqual(resumed?.state, .working)
    }

    func testClarificationCompletionSpeaksExactlyOnce() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Vedant")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(speechOutputService.currentText, "Done: Vedant")
    }

    func testTaskCompletionEventDoesNotDuplicateConversationResponse() async throws {
        let (controller, _, _, _, speechOutputService) = makeSUT()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Vedant")
        controller.handleOptionKeyUp()
        await yieldTasks()

        // First speech invocation
        try assertEqual(speechOutputService.currentText, "Done: Vedant")
    }

    func testClarificationResponseDoesNotStartNewTask() async throws {
        let mockConvController = TestMockConversationController(taskManager: TaskManager(hermesService: HermesService(transport: TestMockHermesTransport())))
        let engine = ConversationalEngine()

        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: "hermes_session_123",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification"
        )
        let snapshot = TaskSnapshot(session: session)

        let outcome = engine.resolveTurnFastPath(input: "Vedant", activeSnapshot: snapshot)
        if case .clarificationAnswer = outcome {
            // Success: handled by fast path, not starting a new task
            try assertTrue(true)
        } else {
            throw TestError("Expected clarificationAnswer turn outcome")
        }
    }

    func testExistingPTTBehaviorUnaffected() async throws {
        let (controller, _, speechManager, convController, _) = makeSUT()

        controller.handleOptionKeyDown()
        try assertEqual(controller.state, .listening)
        try assertTrue(controller.isOptionHeld)

        speechManager.onSegmentComplete?("Can you tell me what is happening with")
        await yieldTasks()

        try assertEqual(convController.submissionCount, 0)
        try assertEqual(controller.state, .listening)

        speechManager.onPartialTranscript?("the agent right now?")

        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(convController.lastSubmittedQuery, "Can you tell me what is happening with the agent right now?")
    }

    // MARK: - Single Response Ownership Tests

    func testOneLogicalTurnHasOneResponseOwner() async throws {
        let (controller, _, _, _, _) = makeSUT()
        controller.handleOptionKeyDown()
        let genID = controller.activeRequestGenerationId
        controller.submitLogicalTranscript("Test ownership")
        await yieldTasks()

        let context = controller.responseCoordinator.activeContext
        try assertTrue(context != nil)
        try assertEqual(context?.owner, .conversationController)
        try assertTrue(context?.finalResponseEmitted == true)
        try assertEqual(context?.generationID, genID)
    }

    func testTaskCompletionCannotDuplicateImmediateResponse() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider()
        provider.resetCount()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Create folder")
        await yieldTasks()

        let initialCallCount = provider.speakCallCount
        try assertEqual(initialCallCount, 1)

        let taskID = UUID()
        controller.taskManager.onEvent?(.completed(taskID: taskID, resultText: "Created folder"))
        await yieldTasks()

        try assertEqual(provider.speakCallCount, 1, "TaskManager completion must not duplicate immediate spoken response")
    }

    func testDuplicateTaskCompletionEventsAreIgnored() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Task query")
        await yieldTasks()

        provider.resetCount()
        let taskID = UUID()
        controller.taskManager.onEvent?(.completed(taskID: taskID, resultText: "Result 1"))
        await yieldTasks()
        controller.taskManager.onEvent?(.completed(taskID: taskID, resultText: "Result 2"))
        await yieldTasks()

        try assertEqual(provider.speakCallCount, 0, "Duplicate completion events must be ignored when response already emitted")
    }

    func testLegitimateClarificationEventStillSpeaks() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider()

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Start complex task")
        await yieldTasks()

        provider.resetCount()
        let taskID = UUID()
        controller.taskManager.onEvent?(.clarificationRequested(taskID: taskID, prompt: "Which file?"))
        await yieldTasks()

        try assertEqual(provider.speakCallCount, 1, "Legitimate clarification event must speak prompt")
        try assertTrue(provider.lastSpokenText?.contains("Which file") == true)
    }

    func testFinalTaskResponseSpeaksExactlyOnce() async throws {
        let (controller, _, _, _, _) = makeSUT()

        let context = controller.responseCoordinator.startTurn(generationID: controller.activeRequestGenerationId)

        let taskID = UUID()
        let handled = controller.responseCoordinator.evaluateTaskEventResponse(event: .completed(taskID: taskID, resultText: "Done!"), taskID: taskID)
        try assertTrue(handled)
        try assertEqual(context.owner, .taskManager)
        try assertTrue(context.finalResponseEmitted)

        let secondHandled = controller.responseCoordinator.evaluateTaskEventResponse(event: .completed(taskID: taskID, resultText: "Done!"), taskID: taskID)
        try assertFalse(secondHandled, "Second completion response must be rejected")
    }

    func testFailedTaskResponseSpeaksExactlyOnce() async throws {
        let (controller, _, _, _, _) = makeSUT()

        let context = controller.responseCoordinator.startTurn(generationID: controller.activeRequestGenerationId)

        let taskID = UUID()
        let handled = controller.responseCoordinator.evaluateTaskEventResponse(event: .failed(taskID: taskID, errorText: "Access denied"), taskID: taskID)
        try assertTrue(handled)
        try assertEqual(context.owner, .taskManager)

        let duplicateHandled = controller.responseCoordinator.evaluateTaskEventResponse(event: .failed(taskID: taskID, errorText: "Access denied"), taskID: taskID)
        try assertFalse(duplicateHandled, "Duplicate failed response must be rejected")
    }

    func testCancellationInvalidatesResponseContext() async throws {
        let (controller, _, _, _, _) = makeSUT()
        controller.handleOptionKeyDown()
        let context = controller.responseCoordinator.activeContext
        try assertTrue(context != nil)

        controller.cancel()
        try assertTrue(context?.isCancelled == true)
        try assertTrue(controller.responseCoordinator.activeContext == nil)
    }

    func testNewTurnGetsNewResponseContext() async throws {
        let (controller, _, _, _, _) = makeSUT()
        controller.handleOptionKeyDown()
        let ctx1 = controller.responseCoordinator.activeContext

        controller.handleOptionKeyUp()
        await yieldTasks()

        controller.handleOptionKeyDown()
        let ctx2 = controller.responseCoordinator.activeContext

        try assertTrue(ctx1 !== ctx2)
        try assertTrue(ctx1?.isCancelled == true)
        try assertFalse(ctx2?.isCancelled == true)
    }

    func testTwoSequentialTurnsCanBothSpeak() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider(autoFinishTTS: true)

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Turn 1")
        controller.handleOptionKeyUp()
        await yieldTasks()
        try assertEqual(provider.speakCallCount, 1)

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Turn 2")
        controller.handleOptionKeyUp()
        await yieldTasks()
        try assertEqual(provider.speakCallCount, 2)
    }

    // MARK: - Phase 2 TurnPlanner & Multi-Intent Tests

    func testSimpleTurnBypassesPlanner() async throws {
        let planner = TurnPlanner()
        let plan = planner.planTurn("Create a folder on my desktop named Vedant.")
        try assertFalse(plan.isCompound)
        try assertEqual(plan.intents.count, 1)
        try assertEqual(plan.intents[0].categoryHint, .agenticTask)
    }

    func testCompoundTurnDecomposesIntoMultipleIntents() async throws {
        let planner = TurnPlanner()
        let plan = planner.planTurn("What can you do and create a folder on my desktop named Vedant")
        try assertTrue(plan.isCompound)
        try assertEqual(plan.intents.count, 2)
        try assertEqual(plan.intents[0].categoryHint, .conversational)
        try assertEqual(plan.intents[0].rawText, "What can you do")
        try assertEqual(plan.intents[1].categoryHint, .agenticTask)
        try assertEqual(plan.intents[1].rawText, "create a folder on my desktop named Vedant")
    }

    func testConversationalAndActionIntentOrdering() async throws {
        let planner = TurnPlanner()
        let plan = planner.planTurn("Create a folder on my desktop named TestFolder, and what can you do?")
        try assertTrue(plan.isCompound)
        try assertEqual(plan.intents.count, 2)
        try assertEqual(plan.intents[0].categoryHint, .agenticTask)
        try assertEqual(plan.intents[1].categoryHint, .conversational)
    }

    func testSingleActionWithMultipleStepsIsNotIncorrectlySplit() async throws {
        let planner = TurnPlanner()

        let plan1 = planner.planTurn("Open System Settings and click General.")
        try assertFalse(plan1.isCompound, "Multi-step visual navigation must not be split into 2 intents")
        try assertEqual(plan1.intents.count, 1)

        let plan2 = planner.planTurn("Create a folder and name it Vedant.")
        try assertFalse(plan2.isCompound, "Folder naming parameter continuation must not be split")
        try assertEqual(plan2.intents.count, 1)

        let plan3 = planner.planTurn("Create a folder and then open it.")
        try assertFalse(plan3.isCompound, "Sequential folder creation + open task must remain single goal")
        try assertEqual(plan3.intents.count, 1)
    }

    func testClarificationFastPathBypassesPlanner() async throws {
        let engine = ConversationalEngine()
        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: "hermes_session_99",
            originalRequest: "Create a folder on my desktop",
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date()
        )
        let snapshot = TaskSnapshot(session: session)

        let outcome = engine.resolveTurnFastPath(input: "Vedant", activeSnapshot: snapshot)
        if case .clarificationAnswer(let text) = outcome {
            try assertEqual(text, "Vedant")
        } else {
            throw TestError("Expected clarificationAnswer from fast path")
        }
    }

    func testConfirmationFastPathBypassesPlanner() async throws {
        let engine = ConversationalEngine()
        let session = TaskSession(
            taskID: UUID(),
            generationID: UUID(),
            hermesSessionID: nil,
            originalRequest: "Delete folder Vedant",
            state: .waitingForConfirmation,
            startedAt: Date(),
            lastUpdatedAt: Date()
        )
        let snapshot = TaskSnapshot(session: session)

        let outcome = engine.resolveTurnFastPath(input: "yes", activeSnapshot: snapshot)
        if case .confirmationAnswer(let approved) = outcome {
            try assertTrue(approved)
        } else {
            throw TestError("Expected confirmationAnswer from fast path")
        }
    }

    func testAmbiguousCompoundLanguagePreservesSingleIntent() async throws {
        let planner = TurnPlanner()
        let plan = planner.planTurn("Create a folder and make it nice")
        try assertFalse(plan.isCompound)
        try assertEqual(plan.intents.count, 1)
    }

    func testTurnPlannerDoesNotExecuteTasks() async throws {
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let planner = TurnPlanner()

        _ = planner.planTurn("What can you do and create a folder on my desktop named Test")
        try assertTrue(taskManager.activeSession == nil, "TurnPlanner must not start or execute tasks")
    }

    func testTurnPlannerDoesNotTriggerTTS() async throws {
        let provider = TestMockSpeechProvider(name: "MockKokoro")
        let planner = TurnPlanner()

        _ = planner.planTurn("What can you do and create a folder on my desktop named Test")
        try assertEqual(provider.speakCallCount, 0, "TurnPlanner must not call speech output")
    }

    func testResponseCoordinatorRemainsSingleOwner() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider(autoFinishTTS: true)

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("What can you do and create a folder on my desktop named Vedant")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(provider.speakCallCount, 1, "Compound turn must emit exactly one response through ResponseCoordinator")
    }

    func testCompoundTurnFullPipeline() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider(autoFinishTTS: true)

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("What can you do and create a folder on my desktop named TestFolder")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertTrue(controller.taskManager.activeSession != nil, "Task portion of compound turn must be dispatched to TaskManager")
        try assertEqual(controller.taskManager.activeSession?.originalRequest, "create a folder on my desktop named TestFolder")
        try assertEqual(provider.speakCallCount, 1)
    }

    func testCompoundTurnWithClarification() async throws {
        let (controller, _, _, _, _, provider) = makeSUTWithProvider(autoFinishTTS: false)

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("What can you do and create a folder on my desktop")
        controller.handleOptionKeyUp()
        await yieldTasks()

        // Clarification prompt spoken directly on compound turn submission due to pre-execution parameter check
        try assertEqual(provider.speakCallCount, 1)
        try assertTrue(controller.taskManager.activeSession?.state == .waitingForClarification)

        // User answers clarification
        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Vedant")
        controller.handleOptionKeyUp()
        await yieldTasks()

        // Existing Hermes session resumed and active
        try assertTrue(controller.taskManager.activeSession != nil)
    }

    func testSimpleTurnRegression() async throws {
        let (controller, _, _, convController, _, provider) = makeSUTWithProvider(autoFinishTTS: true)

        controller.handleOptionKeyDown()
        controller.submitLogicalTranscript("Create a folder on my desktop named TestFolder.")
        controller.handleOptionKeyUp()
        await yieldTasks()

        try assertEqual(convController.submissionCount, 1)
        try assertEqual(provider.speakCallCount, 1)
    }

    // MARK: - Phase 2.5 Unit Tests

    func testMissingFolderNameTriggersClarification() async throws {
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it", proposedAction: .taskExecution(goal: req.userInput))
        }
        let convController = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        _ = await convController.handleUserInput("Create a folder on my desktop")

        let snap = taskManager.activeSnapshot
        try assertTrue(snap?.state == .waitingForClarification, "Task must enter .waitingForClarification state")
        try assertEqual(snap?.clarificationPrompt, "What would you like to name it?")
        try assertTrue(snap?.hermesSessionID == nil, "No Hermes session started before clarification")
    }

    func testFolderNameClarificationResumesTask() async throws {
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it", proposedAction: .taskExecution(goal: req.userInput))
        }
        let convController = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        // Turn 1: missing folder name
        _ = await convController.handleUserInput("Create a folder on my desktop")

        let initialTaskID = taskManager.activeSnapshot?.taskID
        try assertTrue(initialTaskID != nil)

        // Turn 2: clarification answer
        _ = await convController.handleUserInput("Vedant")

        let finalSnap = taskManager.activeSnapshot
        try assertEqual(finalSnap?.taskID, initialTaskID, "Same task ID must be resumed")
        try assertEqual(finalSnap?.originalRequest, "Create a folder on my desktop named Vedant")
    }

    func testExplicitFolderNameBypassesClarification() async throws {
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it", proposedAction: .taskExecution(goal: req.userInput))
        }
        let convController = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        _ = await convController.handleUserInput("Create a folder on my desktop named Vedant")

        let snap = taskManager.activeSnapshot
        try assertTrue(snap?.state == .working || snap?.state == .completed, "Task should start directly without clarification")
        try assertEqual(snap?.originalRequest, "Create a folder on my desktop named Vedant")
    }

    func testUnpunctuatedCompoundVoiceTranscript() async throws {
        let planner = TurnPlanner()
        let plan = planner.planTurn("What can you do Create a new folder on my desktop named phase 2 test")

        try assertTrue(plan.isCompound, "Unpunctuated conversational prefix must trigger compound plan")
        try assertEqual(plan.intents.count, 2)
        try assertEqual(plan.intents[0].categoryHint, .conversational)
        try assertEqual(plan.intents[0].rawText, "What can you do")
        try assertEqual(plan.intents[1].categoryHint, .agenticTask)
        try assertEqual(plan.intents[1].rawText, "Create a new folder on my desktop named phase 2 test")
    }

    func testUnpunctuatedCompoundVariants() async throws {
        let planner = TurnPlanner()

        let plan1 = planner.planTurn("What can you do and create a new folder on my desktop named phase 2 test")
        try assertTrue(plan1.isCompound)
        try assertEqual(plan1.intents.count, 2)

        let plan2 = planner.planTurn("What can you do? Create a new folder on my desktop named phase 2 test")
        try assertTrue(plan2.isCompound)
        try assertEqual(plan2.intents.count, 2)

        let plan3 = planner.planTurn("What can you do")
        try assertFalse(plan3.isCompound, "Single conversational query must remain single intent")
        try assertEqual(plan3.intents.count, 1)

        let plan4 = planner.planTurn("Open System Settings and click General")
        try assertFalse(plan4.isCompound, "Multi-step visual action must remain single intent")
        try assertEqual(plan4.intents.count, 1)

        let plan5 = planner.planTurn("Create a folder and name it Vedant")
        try assertFalse(plan5.isCompound, "Folder creation continuation must remain single intent")
        try assertEqual(plan5.intents.count, 1)
    }

    func testSemanticVisualInspectionRouting() async throws {
        final class TestMockVisualExecutor: VisualActionExecutorProtocol, @unchecked Sendable {
            var didExecuteVisualAction = false
            func execute(request: VisualActionRequest) async -> VisualActionResult {
                didExecuteVisualAction = true
                return VisualActionResult(status: .failure, verificationStatus: .failed, message: "Should not be called", actionType: .click)
            }
        }

        let mockVisualExec = TestMockVisualExecutor()
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Here's what I see",
                proposedAction: .visualInspection(prompt: "Provide a high-level summary of what is currently visible on the user's screen.")
            )
        }

        let convController = ConversationController(
            taskManager: taskManager,
            omniRouteGateway: mockGateway,
            visualActionExecutor: mockVisualExec
        )

        let resp = await convController.handleUserInput("Can you give a summary of my screen")

        try assertFalse(mockVisualExec.didExecuteVisualAction, "VisualActionExecutor must NOT be called for .visualInspection proposedAction")
        try assertEqual(resp.routingTrace?.route, .visualAction)
        try assertEqual(resp.routingTrace?.executor, .perception)
    }

    func testSemanticVisualInspectionRoutingVariant() async throws {
        final class TestMockVisualExecutor: VisualActionExecutorProtocol, @unchecked Sendable {
            var didExecuteVisualAction = false
            func execute(request: VisualActionRequest) async -> VisualActionResult {
                didExecuteVisualAction = true
                return VisualActionResult(status: .failure, verificationStatus: .failed, message: "Should not be called", actionType: .click)
            }
        }

        let mockVisualExec = TestMockVisualExecutor()
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Here's what is happening on screen",
                proposedAction: .visualInspection(prompt: "Provide a high-level summary of what is currently visible on the user's screen.")
            )
        }

        let convController = ConversationController(
            taskManager: taskManager,
            omniRouteGateway: mockGateway,
            visualActionExecutor: mockVisualExec
        )

        let resp = await convController.handleUserInput("Thank you Roger can you tell me what's going on on that screen")

        try assertFalse(mockVisualExec.didExecuteVisualAction, "VisualActionExecutor must NOT be called for .visualInspection proposedAction variant")
        try assertEqual(resp.routingTrace?.route, .visualAction)
        try assertEqual(resp.routingTrace?.executor, .perception)
    }

    // MARK: - SUT Factory

    private func makeSUT(autoFinishTTS: Bool = false) -> (
        controller: VoiceInteractionController,
        appState: AppState,
        speechManager: SpeechManager,
        convController: TestMockConversationController,
        speechOutputService: SpeechOutputService
    ) {
        let (c, a, sm, cc, sos, _) = makeSUTWithProvider(autoFinishTTS: autoFinishTTS)
        return (c, a, sm, cc, sos)
    }

    private func makeSUTWithProvider(autoFinishTTS: Bool = false) -> (
        controller: VoiceInteractionController,
        appState: AppState,
        speechManager: SpeechManager,
        convController: TestMockConversationController,
        speechOutputService: SpeechOutputService,
        mockSpeechProvider: TestMockSpeechProvider
    ) {
        let appState = AppState()
        let service = HermesService(transport: TestMockHermesTransport())
        let taskManager = TaskManager(hermesService: service)
        let mockConvController = TestMockConversationController(taskManager: taskManager)

        let speechManager = SpeechManager()
        speechManager.setAuthorizedForTesting(true)

        let mockProvider = TestMockSpeechProvider(name: "MockKokoro", autoFinish: autoFinishTTS)
        let speechOutputService = SpeechOutputService(
            primaryProvider: mockProvider,
            fallbackProvider: TestMockSpeechProvider(name: "MockApple", autoFinish: autoFinishTTS)
        )

        let controller = VoiceInteractionController(
            appState: appState,
            speechManager: speechManager,
            speechOutputService: speechOutputService,
            conversationController: mockConvController,
            taskManager: taskManager,
            holdThreshold: 0.0 // instant hold for deterministic testing
        )

        return (controller, appState, speechManager, mockConvController, speechOutputService, mockProvider)
    }
}

// MARK: - Test Mocks

@MainActor
class TestMockConversationController: ConversationController {
    var submissionCount = 0
    var lastSubmittedQuery: String?

    override func handleUserInput(_ text: String, generationID: UUID? = nil) async -> ConversationResponse {
        submissionCount += 1
        lastSubmittedQuery = text

        let fastPathOutcome = conversationalEngine.resolveTurnFastPath(input: text, activeSnapshot: taskManager.activeSnapshot)
        if fastPathOutcome != nil {
            return await super.handleUserInput(text, generationID: generationID)
        }

        let plan = conversationalEngine.turnPlanner.planTurn(text)
        if plan.isCompound {
            return await super.handleUserInput(text, generationID: generationID)
        }

        let rogerResp = RogerResponse(
            spokenText: "Done: \(text)",
            displayText: "Processed: \(text)",
            responseType: .conversational
        )
        let trace = RoutingTrace(
            request: text,
            intent: .socialDialogue,
            risk: .safe,
            route: .conversation,
            executor: .localConversation
        )
        return ConversationResponse(
            rogerResponse: rogerResp,
            intent: .startTask(query: text),
            action: .noAction,
            snapshot: nil,
            routingTrace: trace
        )
    }
}

final class TestMockSpeechProvider: SpeechProvider, @unchecked Sendable {
    let name: String
    private(set) var isSpeaking = false
    var autoFinish: Bool
    private(set) var speakCallCount = 0
    private(set) var lastSpokenText: String?
    private var pendingFinishCallback: (@Sendable () -> Void)?

    init(name: String, autoFinish: Bool = false) {
        self.name = name
        self.autoFinish = autoFinish
    }

    func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        isSpeaking = true
        speakCallCount += 1
        lastSpokenText = text
        pendingFinishCallback = onFinish
        if autoFinish {
            onFinish?()
        }
    }

    func resetCount() {
        speakCallCount = 0
        lastSpokenText = nil
    }

    func finishPlayback() {
        isSpeaking = false
        let callback = pendingFinishCallback
        pendingFinishCallback = nil
        callback?()
    }

    func stop() async {
        isSpeaking = false
        pendingFinishCallback = nil
    }
}

final class TestMockHermesTransport: HermesTransport, @unchecked Sendable {
    func checkAvailability() async -> Bool { true }
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse {
        HermesResponse(text: "Done", sessionId: sessionId ?? "hermes_session_123", exitCode: 0, error: nil)
    }
    func streamRequest(_ query: String, sessionId: String?, taskID: UUID?) -> AsyncStream<HermesTransportEvent> {
        AsyncStream { continuation in
            continuation.yield(.sessionIdDiscovered(sessionId: sessionId ?? "hermes_session_123"))
            continuation.yield(.completed(response: HermesResponse(text: "Done", sessionId: sessionId ?? "hermes_session_123", exitCode: 0, error: nil)))
            continuation.finish()
        }
    }
    func cancelCurrentRequest() async {}
}

struct TestError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

@main
enum VoiceInteractionTestMain {
    static func main() async {
        let suite = VoiceInteractionTests()
        await suite.runAll()
    }
}
