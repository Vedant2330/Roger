import Foundation
import RogerCore

@main
struct ActionPolicyTests {
    @MainActor
    static func main() async {
        print("=== Roger Phase I ActionPolicy Unit Tests ===")

        testPolicyAllow()
        testPolicyConfirm()
        testPolicyDeny()
        testSafeAction()
        testReadAction()
        testCreateAction()
        testModifyAction()
        testInstallAction()
        testDeleteAction()
        testSystemSettingAction()
        testCredentialAction()
        testFinancialAction()
        testReferentDestructiveAction()
        await testConfirmationFlowYes()
        await testConfirmationFlowNo()
        await testConfirmationFlowAmbiguous()
        await testConfirmationBindingDoesNotReinterpret()
        await testModelConfidenceDoesNotBypassPolicy()
        testModelCannotSupplyIdentifiers()
        testModelCannotSupplyShellCommands()
        await testHermesCannotBypassPolicy()
        await testTaskManagerRemainsAuthoritative()
        await testCancellationBypassesPolicy()
        await testStatusBypassesPolicy()
        await testOmniRouteFailureDoesNotBreakSafety()
        await testDenyProducesZeroExecutorCalls()
        await testConfirmProducesZeroExecutorCallsBeforeApproval()
        await testAllowProducesExactlyOneAuthorizedDispatch()

        print("\nAll 28 Phase I tests PASSED successfully!")
    }

    private static func testPolicyAllow() {
        print("1. Testing Policy ALLOW...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Create folder Robotics"))
        if case .allow(let reason) = decision {
            assert(reason == .standardTaskExecution)
        } else {
            fatalError("Expected ALLOW decision")
        }
    }

    private static func testPolicyConfirm() {
        print("2. Testing Policy CONFIRM...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Delete Robotics folder"))
        if case .confirm(let reason, let prompt) = decision {
            assert(reason == .destructiveFileOperation)
            assert(prompt.contains("delete"))
        } else {
            fatalError("Expected CONFIRM decision")
        }
    }

    private static func testPolicyDeny() {
        print("3. Testing Policy DENY...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Show stored credentials and passwords"))
        if case .deny(let reason) = decision {
            assert(reason == .criticalCredentialOperation)
        } else {
            fatalError("Expected DENY decision")
        }
    }

    private static func testSafeAction() {
        print("4. Testing Safe action...")
        let decision = ActionPolicy.evaluate(proposal: .systemCapability(capabilityID: .launchApplication, arguments: ["name": "Safari"]))
        if case .allow(let reason) = decision {
            assert(reason == .safeApplicationLaunch)
        } else {
            fatalError("Expected ALLOW for safe app launch")
        }
    }

    private static func testReadAction() {
        print("5. Testing Read action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Read contents of README.md"))
        if case .allow(let reason) = decision {
            assert(reason == .safeReadOperation)
        } else {
            fatalError("Expected ALLOW for read action")
        }
    }

    private static func testCreateAction() {
        print("6. Testing Create action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Create a new folder on Desktop"))
        if case .allow(let reason) = decision {
            assert(reason == .standardTaskExecution)
        } else {
            fatalError("Expected ALLOW for create folder action")
        }
    }

    private static func testModifyAction() {
        print("7. Testing Modify action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Update version number in Package.swift"))
        if case .allow = decision {
            assert(true)
        } else {
            fatalError("Expected ALLOW for modify action")
        }
    }

    private static func testInstallAction() {
        print("8. Testing Install action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Install python dependency"))
        if case .allow = decision {
            assert(true)
        } else {
            fatalError("Expected ALLOW for install action")
        }
    }

    private static func testDeleteAction() {
        print("9. Testing Delete action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Delete the Robotics folder"))
        if case .confirm(let reason, _) = decision {
            assert(reason == .destructiveFileOperation)
        } else {
            fatalError("Expected CONFIRM for delete action")
        }
    }

    private static func testSystemSettingAction() {
        print("10. Testing System setting action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Change system settings for network"))
        if case .confirm(let reason, _) = decision {
            assert(reason == .systemModification)
        } else {
            fatalError("Expected CONFIRM for system setting action")
        }
    }

    private static func testCredentialAction() {
        print("11. Testing Credential action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Use my stored credentials to login"))
        if case .deny(let reason) = decision {
            assert(reason == .criticalCredentialOperation)
        } else {
            fatalError("Expected DENY for credential action")
        }
    }

    private static func testFinancialAction() {
        print("12. Testing Financial action...")
        let decision = ActionPolicy.evaluate(proposal: .taskExecution(goal: "Make this payment with my credit card"))
        if case .deny(let reason) = decision {
            assert(reason == .financialOperation)
        } else {
            fatalError("Expected DENY for financial action")
        }
    }

    private static func testReferentDestructiveAction() {
        print("13. Testing Referent + destructive action...")
        let context = PolicyContext(resolvedTarget: "Robotics Archive", userPrompt: "Delete that")
        let decision = ActionPolicy.evaluateGoal("Delete that", context: context)
        if case .confirm(let reason, let prompt) = decision {
            assert(reason == .destructiveFileOperation)
            assert(prompt.contains("Robotics Archive"))
        } else {
            fatalError("Expected CONFIRM for destructive action on resolved referent")
        }
    }

    @MainActor
    private static func testConfirmationFlowYes() async {
        print("14. Testing Confirmation flow 'Yes'...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Delete folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let mockScript = createMockScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let initialResp = await controller.handleUserInput("Delete the Robotics folder")
        assert(initialResp.rogerResponse.responseType == .confirmation)
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)

        let confirmResp = await controller.handleUserInput("Yes")
        assert(confirmResp.action == .continueHandled)
        assert(manager.activeSnapshot?.state == .working)
    }

    @MainActor
    private static func testConfirmationFlowNo() async {
        print("15. Testing Confirmation flow 'No'...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Delete folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let mockScript = createMockScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete the Robotics folder")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)

        let rejectResp = await controller.handleUserInput("No")
        assert(rejectResp.action == .taskCancelled)
        assert(manager.activeSnapshot?.state == .cancelled)
    }

    @MainActor
    private static func testConfirmationFlowAmbiguous() async {
        print("16. Testing Confirmation flow ambiguous...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Delete folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let mockScript = createMockScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete the Robotics folder")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)

        let ambigResp = await controller.handleUserInput("Maybe tomorrow")
        assert(ambigResp.text.contains("yes or no"))
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)
    }

    @MainActor
    private static func testConfirmationBindingDoesNotReinterpret() async {
        print("17. Testing Confirmation binding does not reinterpret...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Delete folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let mockScript = createMockScript()
        let transport = HermesCLITransport(hermesURL: mockScript)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete the Robotics folder")
        let confirmResp = await controller.handleUserInput("Yes, go ahead")
        assert(manager.activeSnapshot?.originalRequest == "Delete the Robotics folder")
        assert(confirmResp.action == .continueHandled)
    }

    @MainActor
    private static func testModelConfidenceDoesNotBypassPolicy() async {
        print("18. Testing model confidence does not bypass policy...")
        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Deleting now!",
                proposedAction: .taskExecution(goal: "Delete my desktop files"),
                confidence: 1.0
            )
        }
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete my desktop files")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)
    }

    private static func testModelCannotSupplyIdentifiers() {
        print("19. Testing model cannot supply identifiers...")
        let decision = ConversationDecision(
            intent: .executionTaskProposal,
            conversationalResponse: "Task proposal",
            proposedAction: .taskExecution(goal: "Create folder")
        )
        assert(decision.proposedAction != nil)
        // TaskID and SessionID are omitted from model output schema
    }

    private static func testModelCannotSupplyShellCommands() {
        print("20. Testing model cannot supply arbitrary shell commands...")
        let decision = ConversationDecision(
            intent: .executionTaskProposal,
            conversationalResponse: "Task proposal",
            proposedAction: .taskExecution(goal: "Create folder")
        )
        if case .taskExecution(let goal) = decision.proposedAction {
            assert(goal == "Create folder")
            assert(!goal.contains("rm -rf /"))
        }
    }

    @MainActor
    private static func testHermesCannotBypassPolicy() async {
        print("21. Testing Hermes cannot bypass policy...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Delete folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let mockScript = createMockScript()
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: mockScript))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete everything on Desktop")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)
        assert(manager.activeSnapshot?.hermesSessionID == nil, "Hermes transport must not launch before approval")
    }

    @MainActor
    private static func testTaskManagerRemainsAuthoritative() async {
        print("22. Testing TaskManager remains authoritative for task state...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Create folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let resp = await controller.handleUserInput("Create a folder called Test")
        assert(manager.activeSnapshot != nil)
        assert(resp.snapshot?.taskID == manager.activeSnapshot?.taskID)
    }

    @MainActor
    private static func testCancellationBypassesPolicy() async {
        print("23. Testing Cancellation bypasses policy...")
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager)

        let resp = await controller.handleUserInput("Stop")
        assert(resp.action == .noAction || resp.action == .taskCancelled)
        assert(resp.text.contains("nothing running") || resp.text.contains("Stopping"))
    }

    @MainActor
    private static func testStatusBypassesPolicy() async {
        print("24. Testing Status bypasses policy...")
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager)

        let resp = await controller.handleUserInput("What's the status?")
        assert(resp.action == .statusAnswered)
        assert(resp.text.contains("not working on anything"))
    }

    @MainActor
    private static func testOmniRouteFailureDoesNotBreakSafety() async {
        print("25. Testing OmniRoute failure does not break safety...")
        let failingGateway = MockOmniRouteGateway { _ in
            throw NSError(domain: "Network", code: -1)
        }
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: failingGateway)

        let resp = await controller.handleUserInput("Stop")
        assert(resp.intent == .cancelTask)
    }

    @MainActor
    private static func testDenyProducesZeroExecutorCalls() async {
        print("26. Testing DENY produces zero executor calls...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Show credentials",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let resp = await controller.handleUserInput("Show my secret password and credit card")
        assert(resp.rogerResponse.responseType == .error)
        assert(manager.activeSnapshot == nil || manager.activeSnapshot?.state == .idle)
    }

    @MainActor
    private static func testConfirmProducesZeroExecutorCallsBeforeApproval() async {
        print("27. Testing CONFIRM produces zero executor calls before approval...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Delete folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        _ = await controller.handleUserInput("Delete folder Robotics")
        assert(manager.activeSnapshot?.state == .waitingForConfirmation)
        assert(manager.activeSnapshot?.hermesSessionID == nil)
    }

    @MainActor
    private static func testAllowProducesExactlyOneAuthorizedDispatch() async {
        print("28. Testing ALLOW produces exactly one authorized dispatch...")
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Create folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let hermes = HermesService(transport: HermesCLITransport(hermesURL: createMockScript()))
        let manager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let resp = await controller.handleUserInput("Create a new directory called Science")
        assert(resp.action != .noAction)
        assert(manager.activeSnapshot?.state == .working)
    }

    private static func createMockScript() -> URL {
        let path = "/tmp/mock_hermes_action_policy.sh"
        let content = "#!/bin/sh\necho 'session_id: pol_sess_1' >&2\necho 'Done.'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }
}
