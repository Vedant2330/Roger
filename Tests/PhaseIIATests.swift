import Foundation
import RogerCore

@main
enum PhaseIIATests {
    @MainActor
    static func main() async {
        print("=== ROGER — PHASE II-A DIRECT ROUTING & OBSERVABILITY UNIT TESTS ===")

        await testDirectActionRoutingOpenSafari()
        await testDirectActionRoutingSetVolume()
        await testDirectActionFailureHandling()
        await testRoutingTraceConversation()
        await testRoutingTraceDirectAction()
        await testRoutingTraceHermesAgenticTask()
        await testRoutingTraceDestructiveActionSafetyGate()
        await testObservabilityTraceSinkCallback()
        await testVisualQueryRoutingAndExecution()
        await testVisualActionRegression()

        print("\n=== ALL PHASE II-A DIRECT ROUTING & OBSERVABILITY TESTS PASSED 100% ===")
    }

    // MARK: - Helper Script for Mock Hermes

    private static func createMockScript() -> URL {
        let path = "/tmp/mock_hermes_phase2a.sh"
        let content = "#!/bin/sh\necho 'session_id: sess_phase2a' >&2\necho 'Task executed cleanly.'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    // TEST A: Direct action routing ("Open Safari")
    @MainActor
    static func testDirectActionRoutingOpenSafari() async {
        print("\n1. Testing Direct Action Routing ('Open Safari')...")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .systemCapabilityCall,
                conversationalResponse: "Opening Safari",
                proposedAction: .systemCapability(capabilityID: .launchApplication, arguments: ["appName": "Safari"])
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Open Safari")

        assert(taskManager.activeSnapshot == nil, "Hermes MUST NOT be launched for direct capability actions")
        assert(!hermes.isProcessing, "HermesService MUST NOT be processing")
        assert(response.text.contains("Safari"), "Response text MUST be conversationalized by ResponseComposer")
        assert(response.routingTrace?.route == .directAction, "Route MUST be .directAction")
        assert(response.routingTrace?.executor == .directTool, "Executor MUST be .directTool")
        print("   [PASSED] Direct action 'Open Safari' executed through DirectActionEngine without Hermes.")
    }

    // TEST B: Direct action volume ("Set volume to 50")
    @MainActor
    static func testDirectActionRoutingSetVolume() async {
        print("\n2. Testing Direct Action Routing for Volume ('Set volume to 50')...")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .systemCapabilityCall,
                conversationalResponse: "Setting volume",
                proposedAction: .systemCapability(capabilityID: .setVolumeLevel, arguments: ["level": "50"])
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Set volume to 50")

        assert(taskManager.activeSnapshot == nil, "TaskManager MUST NOT start task for volume setting")
        assert(response.text.contains("volume") || response.text.contains("50") || response.text.contains("Done"), "Response MUST reach ResponseComposer")
        assert(response.routingTrace?.route == .directAction, "Route MUST be .directAction")
        assert(response.routingTrace?.executor == .directTool, "Executor MUST be .directTool")
        print("   [PASSED] Direct action volume set executed and traced successfully.")
    }

    // TEST C: Direct action failure simulation
    @MainActor
    static func testDirectActionFailureHandling() async {
        print("\n3. Testing Direct Action Failure Handling...")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .systemCapabilityCall,
                conversationalResponse: "Launching invalid app",
                proposedAction: .systemCapability(capabilityID: .launchApplication, arguments: ["appName": "NonExistentAppXYZ_99"])
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Open NonExistentAppXYZ_99")

        assert(taskManager.activeSnapshot == nil, "Failure MUST NOT spawn Hermes fallback task")
        assert(response.text.contains("Couldn't open") || response.text.contains("NonExistentAppXYZ_99") || response.text.contains("couldn't"), "Failure text MUST reach ResponseComposer")
        assert(response.routingTrace?.verification == "failed", "Verification status MUST be 'failed'")
        print("   [PASSED] Direct action failure handled cleanly through ResponseComposer without Hermes.")
    }

    // TEST D: Routing trace — conversation
    @MainActor
    static func testRoutingTraceConversation() async {
        print("\n4. Testing RoutingTrace for General Conversation ('What is 25 × 18?')...")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .generalKnowledge,
                conversationalResponse: "25 times 18 is 450, sir.",
                proposedAction: nil
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("What is 25 × 18?")

        guard let trace = response.routingTrace else {
            fatalError("RoutingTrace missing on conversation response")
        }

        assert(trace.route == .conversation, "Route MUST be .conversation")
        assert(trace.executor == .localConversation, "Executor MUST be .localConversation")
        assert(trace.intent == .generalKnowledge, "Intent MUST be .generalKnowledge")
        print("   [PASSED] RoutingTrace created accurately for general conversation.")
    }

    // TEST E: Routing trace — direct action
    @MainActor
    static func testRoutingTraceDirectAction() async {
        print("\n5. Testing RoutingTrace for Direct Action ('Lock screen')...")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .systemCapabilityCall,
                conversationalResponse: "Locking screen",
                proposedAction: .systemCapability(capabilityID: .lockScreen, arguments: [:])
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Lock screen")

        guard let trace = response.routingTrace else {
            fatalError("RoutingTrace missing on direct action response")
        }

        assert(trace.route == .directAction, "Route MUST be .directAction")
        assert(trace.executor == .directTool, "Executor MUST be .directTool")
        assert(trace.intent == .systemCapabilityCall, "Intent MUST be .systemCapabilityCall")
        print("   [PASSED] RoutingTrace created accurately for direct tool action.")
    }

    // TEST F: Routing trace — Hermes agentic task
    @MainActor
    static func testRoutingTraceHermesAgenticTask() async {
        print("\n6. Testing RoutingTrace for Hermes Agentic Task ('Organize Downloads')...")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "On it, sir.",
                proposedAction: .taskExecution(goal: "Organize my Downloads folder")
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Organize my Downloads folder")

        guard let trace = response.routingTrace else {
            fatalError("RoutingTrace missing on agentic task response")
        }

        assert(trace.route == .agenticTask, "Route MUST be .agenticTask")
        assert(trace.executor == .hermes, "Executor MUST be .hermes")
        assert(trace.intent == .executionTaskProposal, "Intent MUST be .executionTaskProposal")
        assert(taskManager.activeSnapshot != nil, "TaskManager MUST have active task for agentic execution")
        print("   [PASSED] RoutingTrace created accurately for Hermes agentic task.")
    }

    // TEST G: Routing trace — destructive action safety gate
    @MainActor
    static func testRoutingTraceDestructiveActionSafetyGate() async {
        print("\n7. Testing RoutingTrace for Destructive Action ('Delete the Vedant folder')...")

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "I will delete the folder",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Delete the Vedant folder")

        guard let trace = response.routingTrace else {
            fatalError("RoutingTrace missing on confirmation prompt response")
        }

        assert(trace.route == .destructiveAction || trace.route == .confirmationRequired, "Route MUST be .destructiveAction or .confirmationRequired")
        assert(trace.executor == .policyGate, "Executor MUST be .policyGate")
        assert(trace.verification == "confirmation_required", "Verification MUST be 'confirmation_required'")
        assert(taskManager.activeSnapshot?.state == .waitingForConfirmation, "TaskManager MUST be in .waitingForConfirmation")
        assert(taskManager.activeSnapshot?.hermesSessionID == nil, "Hermes MUST NOT be launched before confirmation")
        print("   [PASSED] RoutingTrace accurately captured safety gate confirmation intercept.")
    }

    // TEST H: Observability Trace Sink Callback
    @MainActor
    static func testObservabilityTraceSinkCallback() async {
        print("\n8. Testing Observability Sink Callback (`onTraceEmitted`)....")

        let mockGateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .socialDialogue,
                conversationalResponse: "Good day, sir.",
                proposedAction: nil
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        var emittedTrace: RoutingTrace?
        controller.onTraceEmitted = { trace in
            emittedTrace = trace
        }

        _ = await controller.handleUserInput("Hello Roger")

        assert(emittedTrace != nil, "Observability sink callback MUST be called")
        assert(emittedTrace?.request == "Hello Roger", "Trace request string MUST match input")
        assert(controller.lastTrace == emittedTrace, "controller.lastTrace MUST equal emitted trace")
        print("   [PASSED] Observability trace sink callback verified successfully.")
    }

    // TEST I: Visual query routing & execution ("What's on my screen right now?")
    @MainActor
    static func testVisualQueryRoutingAndExecution() async {
        print("\n9. Testing Visual Query Routing & In-Memory Perception ('What's on my screen right now?')...")

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Checking your screen now, sir.",
                proposedAction: .visualInspection(prompt: req.userInput)
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("What's on my screen right now?")

        assert(taskManager.activeSnapshot == nil, "Hermes MUST NOT be launched for visual queries")
        assert(!hermes.isProcessing, "HermesService MUST NOT be processing")
        assert(response.routingTrace?.route == .visualAction, "Route MUST be .visualAction")
        assert(response.routingTrace?.executor == .perception, "Executor MUST be .perception")
        assert(response.text.contains("screen") || response.text.contains("read"), "Response text MUST convey visual screen perception result")
        print("   [PASSED] Visual query routed to perception and returned screen analysis without Hermes.")
    }

    // TEST J: Visual action regression ("Click the New Document button")
    @MainActor
    static func testVisualActionRegression() async {
        print("\n10. Testing Visual Action Regression ('Click the New Document button')...")

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Clicked New Document button",
                proposedAction: .visualInspection(prompt: req.userInput)
            )
        }

        let script = createMockScript()
        let transport = HermesCLITransport(hermesURL: script)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway)

        let response = await controller.handleUserInput("Click the New Document button")

        assert(response.routingTrace?.route == .visualAction, "Route MUST be .visualAction")
        assert(response.routingTrace?.executor == .perception, "Executor MUST be .perception")
        print("   [PASSED] Visual action 'Click the New Document button' routed and verified successfully.")
    }
}
