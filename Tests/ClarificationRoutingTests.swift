import Foundation
import RogerCore

@main
struct ClarificationRoutingTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase E Clarification Routing Unit Tests ===")
        fflush(stdout)

        await testClarificationOutputDetectedConservatively()
        await testTaskTransitionsToWaitingForClarification()
        await testPromptIsStored()
        await testActiveTaskRemainsActive()
        await testUserAnswerDoesNotCreateNewTask()
        await testUserAnswerResumesSameHermesSessionAndTaskID()
        await testTaskReturnsToWorkingOnResume()
        await testFinalCompletionWorksAfterClarification()

        print("\n=== ALL CLARIFICATION ROUTING TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func createClarificationScript() -> URL {
        let path = "/tmp/mock_hermes_clarify.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*)
                echo "session_id: clarify_sess_100" >&2
                echo "Done. Organized files into Projects folder."
                ;;
            *)
                echo "session_id: clarify_sess_100" >&2
                echo "Which folder should I use?"
                ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    @MainActor
    private static func createController() -> (ConversationController, TaskManager) {
        let mockURL = createClarificationScript()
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
    private static func testClarificationOutputDetectedConservatively() async {
        print("1. Testing clarification output is detected conservatively...")
        let type1 = InteractionClassifier.classify("Which folder should I use?")
        let type2 = InteractionClassifier.classify("Done. Output saved.")

        assert(ifCaseClarification(type1), "Which folder question must classify as clarification")
        assert(type2 == .normalResult, "Normal statement must classify as normalResult")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testTaskTransitionsToWaitingForClarification() async {
        print("2. Testing task transitions to .waitingForClarification...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Organize files")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .waitingForClarification, "Task state must be .waitingForClarification")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testPromptIsStored() async {
        print("3. Testing prompt is stored...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Organize files")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let prompt = manager.activeSnapshot?.clarificationPrompt
        assert(prompt?.contains("Which folder") == true, "Clarification prompt stored in snapshot")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testActiveTaskRemainsActive() async {
        print("4. Testing active task remains active during waiting...")
        let (controller, manager) = createController()

        let initialSnap = await controller.handleUserInput("Organize files").snapshot
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let activeSnap = manager.activeSnapshot
        assert(activeSnap?.taskID == initialSnap?.taskID, "Task ID matches initial task")
        assert(activeSnap?.state.isActive == true, "Task remains active while waiting")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testUserAnswerDoesNotCreateNewTask() async {
        print("5. Testing user answer does not create a new task...")
        let (controller, manager) = createController()

        let t1 = await controller.handleUserInput("Organize files").snapshot!.taskID
        try? await Task.sleep(nanoseconds: 700_000_000)

        let answerResp = await controller.handleUserInput("Use the Projects folder")
        let t2 = answerResp.snapshot!.taskID

        assert(t1 == t2, "Task ID must remain identical when answering clarification")
        assert(manager.activeSnapshot?.taskID == t1, "Active task ID remains Task 1")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testUserAnswerResumesSameHermesSessionAndTaskID() async {
        print("6. Testing user answer resumes same Hermes session and task ID...")
        let (controller, manager) = createController()

        let initialSnap = await controller.handleUserInput("Organize files").snapshot!
        try? await Task.sleep(nanoseconds: 700_000_000)

        let hermesID1 = manager.activeSnapshot?.hermesSessionID

        _ = await controller.handleUserInput("Projects folder")
        try? await Task.sleep(nanoseconds: 700_000_000)

        let finalSnap = manager.activeSnapshot
        assert(finalSnap?.taskID == initialSnap.taskID, "Task ID remains identical")
        assert(finalSnap?.hermesSessionID == hermesID1, "Hermes session ID remains identical")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testTaskReturnsToWorkingOnResume() async {
        print("7. Testing task returns to .working on resume...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Organize files")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .waitingForClarification, "State waitingForClarification")

        _ = await controller.handleUserInput("Projects folder")
        assert(manager.activeSnapshot?.state == .working || manager.activeSnapshot?.state == .completed, "State returned to .working")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFinalCompletionWorksAfterClarification() async {
        print("8. Testing final completion works after clarification...")
        let (controller, manager) = createController()

        _ = await controller.handleUserInput("Organize files")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        _ = await controller.handleUserInput("Projects folder")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let finalSnap = manager.activeSnapshot
        assert(finalSnap?.state == .completed, "Task completed successfully after clarification answer")
        assert(finalSnap?.resultText?.contains("Projects") == true, "Result text contains final response")
        print("   [PASSED]")
        fflush(stdout)
    }

    private static func ifCaseClarification(_ type: InteractionType) -> Bool {
        if case .clarificationRequested = type { return true }
        return false
    }
}
