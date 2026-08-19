import Foundation
import RogerCore

@main
struct ConversationControllerTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase D ConversationController Unit Tests ===")
        fflush(stdout)

        await testNormalRequestDelegatesToTaskManager()
        await testNormalRequestGeneratesAcknowledgement()
        await testAcknowledgementDoesNotRequireHermesCompletion()
        await testStatusQueryDoesNotCreateHermesTask()
        await testStatusQueryReadsActiveTaskSnapshot()
        await testWorkingTaskProducesWorkingResponse()
        await testCompletedTaskProducesCompletedResponse()
        await testFailedTaskProducesFailureResponse()
        await testCancelCommandCallsTaskManagerCancellation()
        await testCancelWithNoTaskDoesNotCallHermes()
        await testContinueWithActiveWorkingTaskDoesNotCreateAnotherTask()
        await testContinueWithNoAppropriateTaskIsHandledLocally()
        await testOriginalUserRequestIsPreserved()
        await testGenerationIDIsForwardedCorrectly()
        await testResponseRemainsIndependentOfTTS()

        print("\n=== ALL CONVERSATIONCONTROLLER TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func createMockScript() -> URL {
        let path = "/tmp/mock_hermes_cc.sh"
        let content = """
        #!/bin/sh
        echo "session_id: cc_session_1010" >&2
        echo "4"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    private static func createSlowMockScript() -> URL {
        let path = "/tmp/mock_slow_cc.sh"
        let content = """
        #!/bin/sh
        sleep 2
        echo "session_id: cc_session_slow" >&2
        echo "Slow response"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    @MainActor
    private static func createController(slow: Bool = false) -> (ConversationController, TaskManager) {
        let mockURL = slow ? createSlowMockScript() : createMockScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            let lower = req.userInput.lowercased()
            if lower.contains("stop") || lower.contains("cancel") {
                return ConversationDecision(intent: .cancellationRequest, conversationalResponse: "Stopping now, sir.", proposedAction: nil)
            } else if lower.contains("status") {
                return ConversationDecision(intent: .statusQuery, conversationalResponse: nil, proposedAction: nil)
            } else {
                return ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir. I'm working on that now.", proposedAction: .taskExecution(goal: req.userInput))
            }
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)
        return (controller, manager)
    }

    // MARK: - Unit Tests

    @MainActor
    private static func testNormalRequestDelegatesToTaskManager() async {
        print("9. Testing normal request delegates to TaskManager...")
        let (controller, manager) = createController()

        let resp = await controller.handleUserInput("Organize my screenshots")

        assert(resp.action == .taskStarted(taskID: resp.snapshot!.taskID), "Action must be .taskStarted")
        assert(manager.activeSnapshot?.taskID == resp.snapshot?.taskID, "TaskManager active task set")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testNormalRequestGeneratesAcknowledgement() async {
        print("10. Testing normal request generates acknowledgement...")
        let (controller, _) = createController()

        let resp = await controller.handleUserInput("Organize my screenshots")

        assert(resp.text.contains("On it, sir"), "Response must contain first-person acknowledgement")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testAcknowledgementDoesNotRequireHermesCompletion() async {
        print("11. Testing acknowledgement does not require Hermes completion...")
        let (controller, manager) = createController(slow: true)

        let start = Date()
        let resp = await controller.handleUserInput("Organize my screenshots")
        let elapsed = Date().timeIntervalSince(start)

        assert(elapsed < 0.1, "handleUserInput must return acknowledgement immediately (< 100ms)")
        assert(resp.snapshot?.state == .working, "Task must be in .working state when ACK returned")
        assert(manager.activeSnapshot?.state == .working, "Hermes execution continues in background")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStatusQueryDoesNotCreateHermesTask() async {
        print("12. Testing status query does not create Hermes task...")
        let (controller, manager) = createController()

        let resp = await controller.handleUserInput("What's the status?")

        assert(resp.action == .statusAnswered, "Action must be .statusAnswered")
        assert(resp.snapshot == nil, "No Hermes task created for status query when idle")
        assert(manager.activeSnapshot == nil, "TaskManager activeSnapshot remains nil")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStatusQueryReadsActiveTaskSnapshot() async {
        print("13. Testing status query reads active TaskSnapshot...")
        let (controller, manager) = createController(slow: true)

        _ = await controller.handleUserInput("Run slow task")
        let statusResp = await controller.handleUserInput("What's the status?")

        assert(statusResp.action == .statusAnswered, "Action must be .statusAnswered")
        assert(statusResp.text.contains("working"), "Status response describes working task")
        assert(statusResp.snapshot?.taskID == manager.activeSnapshot?.taskID, "Snapshot matches active task")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testWorkingTaskProducesWorkingResponse() async {
        print("14. Testing working task produces working response...")
        let (controller, _) = createController(slow: true)

        _ = await controller.handleUserInput("Task")
        let statusResp = await controller.handleUserInput("What is the status?")

        assert(statusResp.text.contains("still working"), "Working response phrasing verified")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCompletedTaskProducesCompletedResponse() async {
        print("15. Testing completed task produces completed response...")
        let (controller, _) = createController(slow: false)

        _ = await controller.handleUserInput("Fast task")
        try? await Task.sleep(nanoseconds: 800_000_000)

        let statusResp = await controller.handleUserInput("What's the status?")
        assert(statusResp.text.contains("done"), "Completed response phrasing verified")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFailedTaskProducesFailureResponse() async {
        print("16. Testing failed task produces failure response...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Fail query")
        try? await Task.sleep(nanoseconds: 500_000_000)

        let statusResp = await controller.handleUserInput("What's the status?")
        assert(statusResp.text.contains("couldn't complete"), "Failure response phrasing verified")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancelCommandCallsTaskManagerCancellation() async {
        print("17. Testing cancel command calls TaskManager cancellation...")
        let (controller, manager) = createController(slow: true)

        _ = await controller.handleUserInput("Slow task")
        let cancelResp = await controller.handleUserInput("Stop")

        assert(cancelResp.action == .taskCancelled, "Action must be .taskCancelled")
        assert(cancelResp.text.contains("Stopping now"), "Cancel response text verified")
        assert(manager.activeSnapshot?.state == .cancelled, "TaskManager state transitioned to .cancelled")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancelWithNoTaskDoesNotCallHermes() async {
        print("18. Testing cancel with no task does not call Hermes...")
        let (controller, manager) = createController()

        let cancelResp = await controller.handleUserInput("Cancel")

        assert(cancelResp.action == .noAction, "Action must be .noAction when no task active")
        assert(cancelResp.text.contains("nothing running"), "Response text verified")
        assert(manager.activeSnapshot == nil, "No task active")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testContinueWithActiveWorkingTaskDoesNotCreateAnotherTask() async {
        print("19. Testing continue with active working task does not create another task...")
        let (controller, manager) = createController(slow: true)

        let startResp = await controller.handleUserInput("Working task")
        let contResp = await controller.handleUserInput("Continue")

        assert(contResp.action == .continueHandled, "Action must be .continueHandled")
        assert(contResp.snapshot?.taskID == startResp.snapshot?.taskID, "Task ID unchanged")
        assert(manager.activeSnapshot?.taskID == startResp.snapshot?.taskID, "TaskManager active task unchanged")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testContinueWithNoAppropriateTaskIsHandledLocally() async {
        print("20. Testing continue with no appropriate task is handled locally...")
        let (controller, _) = createController()

        let contResp = await controller.handleUserInput("Keep going")

        assert(contResp.action == .noAction, "Action must be .noAction")
        assert(contResp.text.contains("nothing to continue"), "Response text verified")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testOriginalUserRequestIsPreserved() async {
        print("21. Testing original user request is preserved...")
        let (controller, _) = createController()
        let query = "Organize my screenshots into folders by month"

        let resp = await controller.handleUserInput(query)

        assert(resp.snapshot?.originalRequest == query, "Original request query preserved in task")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testGenerationIDIsForwardedCorrectly() async {
        print("22. Testing generation ID is forwarded correctly...")
        let (controller, _) = createController()
        let genID = UUID()

        let resp = await controller.handleUserInput("Query", generationID: genID)

        assert(resp.snapshot?.generationID == genID, "Generation ID forwarded to TaskSession/TaskSnapshot")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testResponseRemainsIndependentOfTTS() async {
        print("24. Testing response remains independent of TTS implementation...")
        let (controller, _) = createController()

        let resp = await controller.handleUserInput("Test request")

        assert(!resp.text.isEmpty, "Response text generated as pure Swift String")
        assert(resp.snapshot != nil, "Snapshot accessible independently")
        print("   [PASSED]")
        fflush(stdout)
    }
}
