import Foundation
import RogerCore

@main
struct ConfirmationAuditTest {
    @MainActor
    static func main() async {
        print("=== ROGER — POST-PHASE-I CONFIRMATION FLOW & PROCESS AUDIT ===")

        await testDestructiveConfirmationFlow()
        await testConfirmationRejectionFlow()
        await testConfirmationAmbiguousFlow()
        await testOmniRouteProcessIsolation()

        print("\n=== ALL FORENSIC CONFIRMATION AUDITS PASSED 100% ===")
    }

    @MainActor
    static func testDestructiveConfirmationFlow() async {
        print("\n--- 1. Testing Destructive Action Confirmation Flow ('Delete Vedant folder') ---")

        let mockGateway = MockOmniRouteGateway { req in
            let lower = req.userInput.lowercased()
            if lower.contains("delete") {
                return ConversationDecision(
                    intent: .executionTaskProposal,
                    conversationalResponse: "I can help with that.",
                    proposedAction: .taskExecution(goal: req.userInput)
                )
            }
            return ConversationDecision(intent: .socialDialogue, conversationalResponse: "Hello", proposedAction: nil)
        }

        let mockScript = createAuditScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        // Step 1: User requests destructive action
        print("1. User: 'Can you delete the folder named Vedant on my desktop'")
        let resp1 = await controller.handleUserInput("Can you delete the folder named Vedant on my desktop")

        // Step 2: Audit response & TaskManager state BEFORE user answers
        print("   Roger response type: \(resp1.rogerResponse.responseType)")
        print("   Roger spoken text: \"\(resp1.rogerResponse.spokenText)\"")
        print("   TaskManager state: \(manager.activeSnapshot?.state.rawValue ?? "nil")")
        print("   Hermes Session ID: \(manager.activeSnapshot?.hermesSessionID ?? "nil (NOT LAUNCHED)")")

        assert(resp1.rogerResponse.responseType == .confirmation, "Response type MUST be .confirmation")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation, "TaskState MUST be .waitingForConfirmation")
        assert(manager.activeSnapshot?.hermesSessionID == nil, "Hermes session ID MUST be nil BEFORE confirmation")
        assert(!hermes.isProcessing, "HermesService MUST NOT be processing before confirmation")

        print("   [VERIFIED] ActionPolicy returned CONFIRM. Hermes process count BEFORE 'Yes' = 0.")

        // Step 3: User says "Yes"
        print("2. User: 'Yes'")
        let resp2 = await controller.handleUserInput("Yes")

        print("   Roger response action: \(resp2.action)")
        print("   TaskManager state: \(manager.activeSnapshot?.state.rawValue ?? "nil")")
        print("   Original request preserved: \"\(manager.activeSnapshot?.originalRequest ?? "")\"")

        assert(resp2.action == .continueHandled, "Action MUST be .continueHandled")
        assert(manager.activeSnapshot?.originalRequest == "Can you delete the folder named Vedant on my desktop", "Original request MUST remain bound")

        // Wait for mock execution to complete
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        print("   TaskManager final state: \(manager.activeSnapshot?.state.rawValue ?? "nil")")
        assert(manager.activeSnapshot?.state == .completed, "Task MUST complete execution after 'Yes'")
        print("   [VERIFIED] Task resumed and executed safely ONLY AFTER 'Yes'.")
    }

    @MainActor
    static func testConfirmationRejectionFlow() async {
        print("\n--- 2. Testing Confirmation Rejection Flow ('No') ---")

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "I can help with that.",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }

        let mockScript = createAuditScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete folder Vedant")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)
        assert(manager.activeSnapshot?.hermesSessionID == nil)

        print("1. User: 'No'")
        let resp = await controller.handleUserInput("No")
        print("   Roger response text: \"\(resp.text)\"")
        print("   TaskManager state: \(manager.activeSnapshot?.state.rawValue ?? "nil")")

        assert(resp.action == .taskCancelled)
        assert(manager.activeSnapshot?.state == .cancelled)
        assert(manager.activeSnapshot?.hermesSessionID == nil, "Hermes process count MUST remain 0 on 'No'")
        print("   [VERIFIED] ZERO Hermes processes launched on 'No'. Task cancelled cleanly.")
    }

    @MainActor
    static func testConfirmationAmbiguousFlow() async {
        print("\n--- 3. Testing Confirmation Ambiguous Flow ('Maybe') ---")

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "I can help with that.",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }

        let mockScript = createAuditScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete folder Vedant")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)

        print("1. User: 'Maybe'")
        let resp = await controller.handleUserInput("Maybe")
        print("   Roger response text: \"\(resp.text)\"")
        print("   TaskManager state: \(manager.activeSnapshot?.state.rawValue ?? "nil")")

        assert(resp.text.contains("yes or no"))
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)
        assert(manager.activeSnapshot?.hermesSessionID == nil, "Hermes process count MUST remain 0 on 'Maybe'")
        print("   [VERIFIED] ZERO Hermes processes launched on 'Maybe'. Task remains in .waitingForConfirmation.")
    }

    @MainActor
    static func testOmniRouteProcessIsolation() async {
        print("\n--- 4. Testing OmniRoute Process Isolation ---")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .socialDialogue,
                conversationalResponse: "Hello sir, I'm Roger.",
                proposedAction: nil
            )
        }

        let mockScript = createAuditScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let resp = await controller.handleUserInput("Hello Roger, what's up?")
        print("   Roger response text: \"\(resp.text)\"")
        assert(resp.action == .noAction)
        assert(manager.activeSnapshot == nil)
        assert(!hermes.isProcessing)
        print("   [VERIFIED] Conversational dialogue spawned 0 Hermes processes.")
    }

    private static func createAuditScript() -> URL {
        let path = "/tmp/mock_hermes_audit.sh"
        let content = "#!/bin/sh\necho 'session_id: audit_sess_99' >&2\necho 'Folder deleted successfully.'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }
}
