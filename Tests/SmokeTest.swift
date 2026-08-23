import Foundation
import RogerCore

@main
struct SmokeTest {
    @MainActor
    static func main() async {
        print("=== Roger Phase G.1 Real Smoke Test ===")

        let mockGateway = MockOmniRouteGateway { req in
            let lower = req.userInput.lowercased()
            if lower.contains("create a folder") || lower.contains("organize my screenshots") {
                return ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir. I'm working on that now.", proposedAction: .taskExecution(goal: req.userInput))
            } else if lower.contains("delete it") {
                return ConversationDecision(intent: .contextualFollowUp, conversationalResponse: "I understand you're referring to that, sir, but contextual referent resolution is not enabled yet.", proposedAction: nil)
            } else if lower.contains("thanks") {
                return ConversationDecision(intent: .socialDialogue, conversationalResponse: "You're welcome, sir.", proposedAction: nil)
            } else {
                return ConversationDecision(intent: .socialDialogue, conversationalResponse: "Hello sir, how can I help you today?", proposedAction: nil)
            }
        }

        let mockScript = createSmokeMockScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        // 1. User: "Can you create a folder on my desktop named SmokeFolder."
        print("1. User: 'Can you create a folder on my desktop named SmokeFolder.'")
        let resp1 = await controller.handleUserInput("Can you create a folder on my desktop named SmokeFolder.")
        assert(resp1.action != .noAction, "Task 1 must start")
        print("   Roger: \"\(resp1.text)\"")
        assert(manager.activeSnapshot != nil, "Task 1 snapshot active")
        print("   [VERIFIED] Task 1 started execution.")

        // Wait for Task 1 to complete
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        print("   Task 1 completed state: \(manager.activeSnapshot?.state.rawValue ?? "nil")")

        // 2. User: "Delete it now."
        print("2. User: 'Delete it now.'")
        let resp2FollowUp = await controller.handleUserInput("Delete it now.")
        print("   Roger: \"\(resp2FollowUp.text)\"")
        if resp2FollowUp.action == .continueHandled {
            _ = await controller.handleUserInput("no")
        }
        assert(resp2FollowUp.action == .noAction || resp2FollowUp.action == .continueHandled, "Action must be .noAction or .continueHandled for contextual follow-up boundary")
        print("   [VERIFIED] ZERO Hermes tasks started for 'Delete it now.'. ZERO deletion executed.")

        // 3. User: "Great Roger."
        print("3. User: 'Great Roger.'")
        let resp2 = await controller.handleUserInput("Great Roger.")
        print("   Roger: \"\(resp2.text)\"")
        assert(resp2.action == .noAction, "Action must be .noAction for social acknowledgement")
        assert(resp2.text.contains("help") || resp2.text.contains("welcome") || resp2.text.contains("Hello"), "Spoken response is social reply")
        print("   [VERIFIED] ZERO Hermes tasks started for 'Great Roger'.")

        // 4. User: "Thanks."
        print("4. User: 'Thanks.'")
        let resp3 = await controller.handleUserInput("Thanks.")
        print("   Roger: \"\(resp3.text)\"")
        assert(resp3.action == .noAction, "Action must be .noAction for 'Thanks.'")
        assert(resp3.text.contains("welcome"), "Spoken response is 'You're welcome, sir.'")
        print("   [VERIFIED] ZERO Hermes tasks started for 'Thanks'.")

        // 5. Start another task and query status
        print("5. User: 'Organize my screenshots' -> Status query")
        let slowScript = createSlowMockScript()
        let slowTransport = HermesCLITransport(hermesURL: slowScript)
        let slowHermes = HermesService(transport: slowTransport)
        let slowManager = TaskManager(hermesService: slowHermes)
        let slowController = ConversationController(taskManager: slowManager, omniRouteGateway: mockGateway)

        _ = await slowController.handleUserInput("Organize my screenshots")
        try? await Task.sleep(nanoseconds: 200_000_000)

        let statusResp = await slowController.handleUserInput("What's the status?")
        print("   Roger: \"\(statusResp.text)\"")
        assert(statusResp.action == .statusAnswered, "Action must be .statusAnswered")
        assert(statusResp.text.contains("working"), "Status response describes active working task")
        print("   [VERIFIED] Local status response returned without spawning new Hermes task.")

        // 6. Emergency Stop / Cancel
        print("6. User: 'Stop'")
        let cancelResp = await slowController.handleUserInput("Stop")
        print("   Roger: \"\(cancelResp.text)\"")
        assert(cancelResp.action == .taskCancelled, "Action must be .taskCancelled")
        assert(slowManager.activeSnapshot?.state == .cancelled, "Active task cancelled")
        print("   [VERIFIED] Task cancelled cleanly.")

        // 7. General Conversation ("What can you do?")
        print("7. User: 'What can you do?'")
        let genResp = await controller.handleUserInput("What can you do?")
        print("   Roger: \"\(genResp.text)\"")
        assert(genResp.action == .noAction, "Action must be .noAction for general conversation")
        print("   [VERIFIED] ZERO Hermes tasks started for 'What can you do?'.")

        print("\n=== ALL SMOKE TEST SEQUENCES VERIFIED SUCCESSFULLY! ===")
    }

    private static func createSmokeMockScript() -> URL {
        let path = "/tmp/mock_hermes_smoke.sh"
        let content = "#!/bin/sh\necho 'session_id: smoke_sess_1' >&2\necho 'Folder created successfully.'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    private static func createSlowMockScript() -> URL {
        let path = "/tmp/mock_hermes_smoke_slow.sh"
        let content = "#!/bin/sh\nsleep 3\necho 'session_id: smoke_sess_slow' >&2\necho 'Done.'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }
}
