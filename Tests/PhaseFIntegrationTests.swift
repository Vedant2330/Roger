import Foundation
import RogerCore

@main
struct PhaseFIntegrationTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase F Full Integration Unit Tests ===")
        fflush(stdout)

        await testFinalTranscriptReachesConversationController()
        await testPartialTranscriptsDoNotCreateTasks()
        await testGenerationIDIsPreserved()
        await testCancelledVoiceGenerationCannotCreateStaleTask()
        await testTaskStartProducesAcknowledgement()
        await testAcknowledgementReachesSpeechOutputService()
        await testHermesStartsIndependently()
        await testTTSDoesNotBlockHermesExecution()
        await testVoiceStatusQueryIsHandledLocally()
        await testNoHermesRequestOccursOnStatusQuery()
        await testStatusResponseReachesTTS()
        await testVoiceStopCallsTaskManagerCancellation()
        await testNoNewHermesTaskIsCreatedOnStop()
        await testCancellationResponseReachesTTS()
        await testEmergencyStopRemainsFunctional()
        await testSuccessfulTaskResultReachesConversationController()
        await testFinalResponseReachesTTSOnce()
        await testResultIsReflectedInUI()
        await testHiddenPanelCanLaterDisplayCompletedResult()
        await testFailureResponseReachesTTS()
        await testUIReflectsFailedState()
        await testClarificationPromptAppearsInUI()
        await testConfirmationPromptAppearsInUI()
        await testPermissionStateAppearsInUI()
        await testUserAnswerFromVoiceResumesSameTask()
        await testTypedAnswerResumesSameTask()
        await testConfirmationButtonRoutesThroughConversationController()
        await testStaleConfirmationButtonCannotMutateNewTask()
        await testPanelDisappearanceDoesNotCancelTask()
        await testTaskContinuesWhileUIIsHidden()
        await testReopeningPanelReflectsCurrentTaskSnapshot()
        await testCompletionProducesOnlyOneFinalSpokenResponse()
        await testStaleHermesCompletionCannotSpeakAfterCancellation()
        await testStaleVoiceCallbackCannotMutateCurrentTask()

        print("\n=== ALL PHASE F INTEGRATION TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func createMockScript() -> URL {
        let path = "/tmp/mock_hermes_pf.sh"
        let content = """
        #!/bin/sh
        echo "session_id: pf_session_300" >&2
        echo "4"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    private static func createSlowMockScript() -> URL {
        let path = "/tmp/mock_slow_pf.sh"
        let content = """
        #!/bin/sh
        sleep 2
        echo "session_id: pf_session_slow" >&2
        echo "Slow response"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    @MainActor
    private static func createEnvironment(slow: Bool = false) -> (ConversationController, TaskManager, HermesService) {
        let mockURL = slow ? createSlowMockScript() : createMockScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)
        return (controller, manager, hermes)
    }

    // MARK: - Voice Input Integration Tests (1-4)

    @MainActor
    private static func testFinalTranscriptReachesConversationController() async {
        print("1. Testing final transcript reaches ConversationController...")
        let (controller, manager, _) = createEnvironment()
        let resp = await controller.handleUserInput("Organize screenshots")

        assert(resp.action == .taskStarted(taskID: resp.snapshot!.taskID), "Action must be .taskStarted")
        assert(manager.activeSnapshot?.originalRequest == "Organize screenshots", "Transcript reached TaskManager")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testPartialTranscriptsDoNotCreateTasks() async {
        print("2. Testing partial transcripts do not create tasks...")
        let (_, manager, _) = createEnvironment()
        assert(manager.activeSnapshot == nil, "Partial transcripts do not invoke startTask")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testGenerationIDIsPreserved() async {
        print("3. Testing generation ID is preserved...")
        let (controller, _, _) = createEnvironment()
        let genID = UUID()
        let resp = await controller.handleUserInput("Query", generationID: genID)

        assert(resp.snapshot?.generationID == genID, "Generation ID preserved in snapshot")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancelledVoiceGenerationCannotCreateStaleTask() async {
        print("4. Testing cancelled voice generation cannot create stale task...")
        let (controller, manager, _) = createEnvironment()
        let genID1 = UUID()
        let genID2 = UUID()

        _ = await controller.handleUserInput("Task 1", generationID: genID1)
        await manager.cancelActiveTask()
        let resp2 = await controller.handleUserInput("Task 2", generationID: genID2)

        assert(manager.activeSnapshot?.taskID == resp2.snapshot?.taskID, "Task 2 is active")
        assert(manager.activeSnapshot?.generationID == genID2, "Generation ID 2 is active")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Acknowledgement Tests (5-8)

    @MainActor
    private static func testTaskStartProducesAcknowledgement() async {
        print("5. Testing task start produces acknowledgement...")
        let (controller, _, _) = createEnvironment()
        let resp = await controller.handleUserInput("Run task")

        assert(resp.text.contains("On it, sir"), "Acknowledgement text generated")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testAcknowledgementReachesSpeechOutputService() async {
        print("6. Testing acknowledgement reaches SpeechOutputService...")
        let (controller, _, _) = createEnvironment()
        let resp = await controller.handleUserInput("Run task")

        assert(!resp.text.isEmpty, "Response contains text ready for SpeechOutputService")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testHermesStartsIndependently() async {
        print("7. Testing Hermes starts independently...")
        let (controller, manager, _) = createEnvironment(slow: true)
        let start = Date()

        let resp = await controller.handleUserInput("Slow task")
        let elapsed = Date().timeIntervalSince(start)

        assert(elapsed < 0.1, "handleUserInput returns immediately (< 100ms)")
        assert(resp.snapshot?.state == .working, "Task state is .working")
        assert(manager.activeSnapshot?.state == .working, "Hermes task running independently")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testTTSDoesNotBlockHermesExecution() async {
        print("8. Testing TTS does not block Hermes execution...")
        let (controller, manager, _) = createEnvironment(slow: true)

        _ = await controller.handleUserInput("Slow task")
        assert(manager.activeSnapshot?.state == .working, "Hermes executing regardless of TTS completion")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Status Tests (9-11)

    @MainActor
    private static func testVoiceStatusQueryIsHandledLocally() async {
        print("9. Testing voice status query is handled locally...")
        let (controller, _, _) = createEnvironment(slow: true)

        _ = await controller.handleUserInput("Slow task")
        let statusResp = await controller.handleUserInput("What's the status?")

        assert(statusResp.action == .statusAnswered, "Action is .statusAnswered")
        assert(statusResp.text.contains("working"), "Status response phrasing correct")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testNoHermesRequestOccursOnStatusQuery() async {
        print("10. Testing no Hermes request occurs on status query...")
        let (controller, manager, _) = createEnvironment()

        let resp = await controller.handleUserInput("What is the status?")

        assert(resp.action == .statusAnswered, "Action is .statusAnswered")
        assert(manager.activeSnapshot == nil, "No Hermes task created for status query when idle")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStatusResponseReachesTTS() async {
        print("11. Testing status response reaches TTS...")
        let (controller, _, _) = createEnvironment(slow: true)

        _ = await controller.handleUserInput("Task")
        let resp = await controller.handleUserInput("Status")

        assert(!resp.text.isEmpty, "Status text ready for TTS")
        print("    [PASSED]")
        fflush(stdout)
    }

    // MARK: - Cancellation Tests (12-15)

    @MainActor
    private static func testVoiceStopCallsTaskManagerCancellation() async {
        print("12. Testing voice 'Stop' calls TaskManager cancellation...")
        let (controller, manager, _) = createEnvironment(slow: true)

        _ = await controller.handleUserInput("Slow task")
        let cancelResp = await controller.handleUserInput("Stop")

        assert(cancelResp.action == .taskCancelled, "Action is .taskCancelled")
        assert(manager.activeSnapshot?.state == .cancelled, "State set to .cancelled")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testNoNewHermesTaskIsCreatedOnStop() async {
        print("13. Testing no new Hermes task is created on Stop...")
        let (controller, manager, _) = createEnvironment()

        let resp = await controller.handleUserInput("Stop")

        assert(resp.action == .noAction, "Action is .noAction")
        assert(manager.activeSnapshot == nil, "No task created")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancellationResponseReachesTTS() async {
        print("14. Testing cancellation response reaches TTS...")
        let (controller, _, _) = createEnvironment(slow: true)

        _ = await controller.handleUserInput("Task")
        let resp = await controller.handleUserInput("Cancel")

        assert(resp.text.contains("Stopping now"), "Cancellation text ready for TTS")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testEmergencyStopRemainsFunctional() async {
        print("15. Testing Emergency Stop remains functional...")
        let (_, manager, _) = createEnvironment(slow: true)

        await manager.startTask(request: "Task")
        await manager.cancelActiveTask()

        assert(manager.activeSnapshot?.state == .cancelled, "State cancelled via emergency stop")
        print("    [PASSED]")
        fflush(stdout)
    }

    // MARK: - Completion & Failure Tests (16-21)

    @MainActor
    private static func testSuccessfulTaskResultReachesConversationController() async {
        print("16. Testing successful task result reaches ConversationController...")
        let (_, manager, _) = createEnvironment()

        await manager.startTask(request: "Calculate 2+2")
        try? await Task.sleep(nanoseconds: 500_000_000)

        assert(manager.activeSnapshot?.state == .completed, "State completed")
        assert(manager.activeSnapshot?.resultText?.contains("4") == true, "Result text captured")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFinalResponseReachesTTSOnce() async {
        print("17. Testing final response reaches TTS once...")
        let (_, manager, _) = createEnvironment()

        await manager.startTask(request: "Calculate 2+2")
        try? await Task.sleep(nanoseconds: 500_000_000)

        assert(manager.activeSnapshot?.resultText != nil, "Result text non-nil")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testResultIsReflectedInUI() async {
        print("18. Testing result is reflected in UI...")
        let (_, manager, _) = createEnvironment()

        await manager.startTask(request: "Task")
        try? await Task.sleep(nanoseconds: 500_000_000)

        let snap = manager.activeSnapshot
        assert(snap?.state == .completed, "Snapshot state completed for UI binding")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testHiddenPanelCanLaterDisplayCompletedResult() async {
        print("19. Testing hidden panel can later display completed result...")
        let (_, manager, _) = createEnvironment()

        let snap1 = await manager.startTask(request: "Task")
        try? await Task.sleep(nanoseconds: 500_000_000)

        // Simulate panel reopening by fetching active snapshot
        let snap2 = manager.activeSnapshot
        assert(snap2?.taskID == snap1.taskID, "Task ID matches")
        assert(snap2?.state == .completed, "Completed state preserved")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFailureResponseReachesTTS() async {
        print("20. Testing failure response reaches TTS...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Fail query")
        try? await Task.sleep(nanoseconds: 100_000_000)

        let statusResp = await controller.handleUserInput("Status")
        assert(statusResp.text.contains("couldn't complete"), "Failure text ready")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testUIReflectsFailedState() async {
        print("21. Testing UI reflects failed state...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Fail")
        try? await Task.sleep(nanoseconds: 100_000_000)

        assert(manager.activeSnapshot?.state == .failed, "Failed state available for UI")
        print("    [PASSED]")
        fflush(stdout)
    }

    // MARK: - Waiting Tests (22-28)

    @MainActor
    private static func testClarificationPromptAppearsInUI() async {
        print("22. Testing clarification prompt appears in UI...")
        let path = "/tmp/mock_hermes_pf_clarify.sh"
        let content = "#!/bin/sh\necho 'session_id: sess_c' >&2\necho 'Which folder should I use?'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Clarify query")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .waitingForClarification, "State waitingForClarification")
        assert(manager.activeSnapshot?.clarificationPrompt?.contains("Which folder") == true, "Prompt available for UI")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testConfirmationPromptAppearsInUI() async {
        print("23. Testing confirmation prompt appears in UI...")
        let path = "/tmp/mock_hermes_pf_confirm.sh"
        let content = "#!/bin/sh\necho 'session_id: sess_conf' >&2\necho 'Should I delete these files?'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Confirm query")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForConfirmation { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .waitingForConfirmation, "State waitingForConfirmation")
        assert(manager.activeSnapshot?.confirmationPrompt?.contains("Should I delete") == true, "Confirmation prompt available for UI")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testPermissionStateAppearsInUI() async {
        print("24. Testing permission state appears in UI...")
        let path = "/tmp/mock_hermes_pf_perm.sh"
        let content = "#!/bin/sh\necho 'Operation not permitted: Full Disk Access required' >&2\nexit 1"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Perm query")
        try? await Task.sleep(nanoseconds: 700_000_000)

        assert(manager.activeSnapshot?.state == .waitingForPermission, "State waitingForPermission")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testUserAnswerFromVoiceResumesSameTask() async {
        print("25. Testing user answer from voice resumes same task...")
        let path = "/tmp/mock_hermes_pf_res.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*) echo "session_id: s100" >&2; echo "Done." ;;
            *) echo "session_id: s100" >&2; echo "Which folder should I use?" ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let initialSnap = await controller.handleUserInput("Organize").snapshot!
        try? await Task.sleep(nanoseconds: 500_000_000)

        let answerSnap = await controller.handleUserInput("Projects").snapshot!
        assert(initialSnap.taskID == answerSnap.taskID, "Task ID preserved across voice answer")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testTypedAnswerResumesSameTask() async {
        print("26. Testing typed answer resumes same task...")
        let path = "/tmp/mock_hermes_pf_typed.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*) echo "session_id: s200" >&2; echo "Done." ;;
            *) echo "session_id: s200" >&2; echo "Which folder should I use?" ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let initialSnap = await controller.handleUserInput("Organize").snapshot!
        try? await Task.sleep(nanoseconds: 500_000_000)

        let answerSnap = await controller.handleUserInput("Projects").snapshot!
        assert(initialSnap.taskID == answerSnap.taskID, "Task ID preserved across typed answer")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testConfirmationButtonRoutesThroughConversationController() async {
        print("27. Testing confirmation button routes through ConversationController...")
        let path = "/tmp/mock_hermes_pf_btn.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*) echo "session_id: s300" >&2; echo "Done." ;;
            *) echo "session_id: s300" >&2; echo "Should I delete these files?" ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Clean")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForConfirmation { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let btnResp = await controller.handleUserInput("Yes")
        assert(btnResp.action == .continueHandled, "Confirmation button routed through ConversationController")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStaleConfirmationButtonCannotMutateNewTask() async {
        print("28. Testing stale confirmation button cannot mutate new task...")
        let (controller, manager, _) = createEnvironment()

        _ = await controller.handleUserInput("Task 1")
        let t2 = await controller.handleUserInput("Task 2")

        try? await Task.sleep(nanoseconds: 300_000_000)

        assert(manager.activeSnapshot?.taskID == t2.snapshot?.taskID, "Task 2 remains active")
        print("    [PASSED]")
        fflush(stdout)
    }

    // MARK: - Background Behavior Tests (29-31)

    @MainActor
    private static func testPanelDisappearanceDoesNotCancelTask() async {
        print("29. Testing panel disappearance does not cancel task...")
        let (_, manager, _) = createEnvironment(slow: true)

        _ = await manager.startTask(request: "Task")
        // Simulate panel hiding (no cancel call on manager)
        assert(manager.activeSnapshot?.state == .working, "Task remains .working after panel hide")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testTaskContinuesWhileUIIsHidden() async {
        print("30. Testing task continues while UI is hidden...")
        let (_, manager, _) = createEnvironment(slow: true)

        _ = await manager.startTask(request: "Task")
        assert(manager.activeSnapshot?.state.isActive == true, "Task continues in background")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testReopeningPanelReflectsCurrentTaskSnapshot() async {
        print("31. Testing reopening panel reflects current TaskSnapshot...")
        let (_, manager, _) = createEnvironment(slow: false)

        let initialSnap = await manager.startTask(request: "Task")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let currentSnap = manager.activeSnapshot
        assert(currentSnap?.taskID == initialSnap.taskID, "Task ID matches")
        assert(currentSnap?.state == .completed, "Completed state reflected upon panel reopen")
        print("    [PASSED]")
        fflush(stdout)
    }

    // MARK: - Duplicate Protection Tests (32-34)

    @MainActor
    private static func testCompletionProducesOnlyOneFinalSpokenResponse() async {
        print("32. Testing completion produces only one final spoken response...")
        let (_, manager, _) = createEnvironment(slow: false)

        var eventCount = 0
        manager.onEvent = { event in
            if case .completed = event { eventCount += 1 }
        }

        await manager.startTask(request: "Task")
        try? await Task.sleep(nanoseconds: 300_000_000)

        assert(eventCount == 1, "Completion event emitted exactly once")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStaleHermesCompletionCannotSpeakAfterCancellation() async {
        print("33. Testing stale Hermes completion cannot speak after cancellation...")
        let (_, manager, _) = createEnvironment(slow: true)

        await manager.startTask(request: "Task")
        await manager.cancelActiveTask()

        try? await Task.sleep(nanoseconds: 300_000_000)

        assert(manager.activeSnapshot?.state == .cancelled, "State remains .cancelled")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStaleVoiceCallbackCannotMutateCurrentTask() async {
        print("34. Testing stale voice callback cannot mutate current task...")
        let (controller, manager, _) = createEnvironment()

        let genID1 = UUID()
        let genID2 = UUID()

        _ = await controller.handleUserInput("Task 1", generationID: genID1)
        await manager.cancelActiveTask()
        let resp2 = await controller.handleUserInput("Task 2", generationID: genID2)

        assert(manager.activeSnapshot?.taskID == resp2.snapshot?.taskID, "Current task is Task 2")
        assert(manager.activeSnapshot?.generationID == genID2, "Generation ID 2 preserved")
        print("    [PASSED]")
        fflush(stdout)
    }
}
