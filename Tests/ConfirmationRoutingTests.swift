import Foundation
import RogerCore

@main
struct ConfirmationRoutingTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase E Confirmation Routing Unit Tests ===")
        fflush(stdout)

        await testConfirmationOutputDetectedConservatively()
        await testTaskTransitionsToWaitingForConfirmation()
        await testConfirmationPromptIsStored()
        await testPositiveAnswerResumesSameHermesSession()
        await testNegativeAnswerCancelsTaskSafely()
        await testAmbiguousApprovalDoesNotApproveAction()
        await testConfirmationCanEventuallyComplete()
        await testCancellationWhileWaitingCancelsTask()

        print("\n=== ALL CONFIRMATION ROUTING TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func createConfirmationScript() -> URL {
        let path = "/tmp/mock_hermes_confirm.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*)
                echo "session_id: confirm_sess_200" >&2
                echo "Done. Deleted 12 duplicate files."
                ;;
            *)
                echo "session_id: confirm_sess_200" >&2
                echo "I found 12 duplicate files. Should I delete them?"
                ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    @MainActor
    private static func createController() -> (ConversationController, TaskManager) {
        let mockURL = createConfirmationScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir.", proposedAction: .taskExecution(goal: req.userInput))
        }
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)
        return (controller, manager)
    }

    @MainActor
    private static func testConfirmationOutputDetectedConservatively() async {
        print("10. Testing confirmation output detected conservatively...")
        let type1 = InteractionClassifier.classify("I found 12 duplicate files. Should I delete them?")
        let type2 = InteractionClassifier.classify("File scan completed.")

        assert(ifCaseConfirmation(type1), "Should I delete question must classify as confirmation")
        assert(type2 == .normalResult, "Normal result must classify as normalResult")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testTaskTransitionsToWaitingForConfirmation() async {
        print("11. Testing task transitions to .waitingForConfirmation...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Clean duplicates")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForConfirmation { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .waitingForConfirmation, "State must be .waitingForConfirmation")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testConfirmationPromptIsStored() async {
        print("12. Testing confirmation prompt is stored...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Clean duplicates")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForConfirmation { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let prompt = manager.activeSnapshot?.confirmationPrompt
        assert(prompt?.contains("Should I delete") == true, "Confirmation prompt stored")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testPositiveAnswerResumesSameHermesSession() async {
        print("13. Testing positive answer resumes same Hermes session...")
        let (controller, manager) = createController()

        let t1 = await controller.handleUserInput("Clean duplicates").snapshot!.taskID
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForConfirmation { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let sessionID1 = manager.activeSnapshot?.hermesSessionID

        let yesResp = await controller.handleUserInput("Yes, go ahead")
        try? await Task.sleep(nanoseconds: 500_000_000)

        let finalSnap = manager.activeSnapshot
        assert(yesResp.text.contains("Proceeding"), "Response text acknowledges affirmative confirmation")
        assert(finalSnap?.taskID == t1, "Task ID preserved")
        assert(finalSnap?.hermesSessionID == sessionID1, "Session ID preserved")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testNegativeAnswerCancelsTaskSafely() async {
        print("14. Testing negative answer cancels task safely...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Clean duplicates")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForConfirmation { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let noResp = await controller.handleUserInput("No, don't do that")

        assert(noResp.action == .taskCancelled, "Negative response cancels task")
        assert(noResp.text.contains("Cancelling that action"), "Response phrasing acknowledges denial")
        assert(manager.activeSnapshot?.state == .cancelled, "State set to .cancelled")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testAmbiguousApprovalDoesNotApproveAction() async {
        print("15. Testing ambiguous approval does not approve action...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Clean duplicates")
        try? await Task.sleep(nanoseconds: 500_000_000)

        let ambResp = await controller.handleUserInput("I guess so")

        assert(ambResp.text.contains("clear yes or no"), "Ambiguous input prompts for clear yes/no")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation, "Task state remains .waitingForConfirmation")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testConfirmationCanEventuallyComplete() async {
        print("16. Testing confirmation can eventually complete...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Clean duplicates")
        try? await Task.sleep(nanoseconds: 500_000_000)

        _ = await controller.handleUserInput("Yes")
        try? await Task.sleep(nanoseconds: 500_000_000)

        assert(manager.activeSnapshot?.state == .completed, "State completed after yes")
        assert(manager.activeSnapshot?.resultText?.contains("Deleted 12") == true, "Result text stored")
        print("    [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancellationWhileWaitingCancelsTask() async {
        print("17. Testing cancellation while waiting cancels task...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Clean duplicates")
        try? await Task.sleep(nanoseconds: 500_000_000)

        let stopResp = await controller.handleUserInput("Stop")

        assert(stopResp.action == .taskCancelled, "Action is .taskCancelled")
        assert(manager.activeSnapshot?.state == .cancelled, "State transitioned to .cancelled")
        print("    [PASSED]")
        fflush(stdout)
    }

    private static func ifCaseConfirmation(_ type: InteractionType) -> Bool {
        if case .confirmationRequested = type { return true }
        return false
    }
}
