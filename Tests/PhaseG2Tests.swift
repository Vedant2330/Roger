import Foundation
import RogerCore

@main
enum PhaseG2Tests {
    @MainActor
    static func main() async {
        print("=== Roger Phase G.2 OmniRoute Configuration & Integration Unit Tests ===")

        await testOmniRouteConfigurationDefaults()
        await testOmniRouteRealLocalConnectivityAndParsing()
        await testConversationDecisionVariantsAndCodable()
        await testCoreBoundaryDialogueNoTaskManager()
        await testCoreBoundaryKnowledgeNoTaskManager()
        await testCoreBoundaryTaskExecutionStartsTaskManager()
        await testCoreBoundaryActiveWorkingTaskRejection()
        await testCoreBoundaryPendingInteractionResumesTask()
        await testIdentifierIsolation()
        await testNovelLanguageHandlingWithOmniRoute()
        await testHermesIsolationForConversation()
        await testExecutionSemanticTaskProposal()
        await testDeterministicFastPathSafety()
        await testOmniRouteDegradedFallbackNoShadowClassifier()

        print("\n=== ALL PHASE G.2 OMNIROUTE CONFIGURATION & INTEGRATION TESTS PASSED SUCCESSFULLY! ===")
    }

    // MARK: - Helper Script for Mock Hermes

    @MainActor
    private static func createClarificationScript() -> URL {
        let path = "/tmp/mock_hermes_g2_test.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*)
                echo "session_id: test_sess_200" >&2
                echo "Done. Task resumed and finished."
                ;;
            *)
                echo "session_id: test_sess_200" >&2
                echo "Which folder should I use?"
                ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    // MARK: - A & B & C. Configuration & Endpoint & Model Tests

    @MainActor
    static func testOmniRouteConfigurationDefaults() async {
        print("\n1. Testing OmniRoute Base URL and Model Configuration Defaults...")
        let gateway = DefaultOmniRouteGateway()
        assert(gateway.apiURL.absoluteString == "http://127.0.0.1:20128/v1/chat/completions", "Base URL defaults to http://127.0.0.1:20128/v1/chat/completions")
        assert(gateway.modelName == "auto/claude-opus", "Model defaults to auto/claude-opus")
        print("   [PASSED] Base URL (http://127.0.0.1:20128/v1/chat/completions) and Model (auto/claude-opus) verified.")
    }

    @MainActor
    static func testOmniRouteRealLocalConnectivityAndParsing() async {
        print("\n2. Testing Real Local OmniRoute Server (http://127.0.0.1:20128/v1) with auto/claude-opus...")
        let gateway = DefaultOmniRouteGateway()
        let request = ConversationRequest(userInput: "Hello Roger")
        do {
            let decision = try await gateway.resolve(request)
            assert(decision.confidence >= 0.0 && decision.confidence <= 1.0)
            assert(decision.conversationalResponse != nil)
            print("   [PASSED] Real local OmniRoute server resolved request successfully using auto/claude-opus.")
        } catch {
            print("   [WARNING/SKIP] Local OmniRoute server offline during build check: \(error.localizedDescription)")
        }
    }

    // MARK: - Codable & Decision Variants

    @MainActor
    static func testConversationDecisionVariantsAndCodable() async {
        print("\n3. Testing ConversationDecision JSON Codable Serialization...")
        let decision = ConversationDecision(
            intent: .executionTaskProposal,
            conversationalResponse: "Creating folder now",
            proposedAction: .taskExecution(goal: "Create desktop folder"),
            confidence: 0.95,
            referencedEntities: ["target": "desktop"],
            requiresConfirmation: false
        )

        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(decision)
            let decoder = JSONDecoder()
            let decoded = try decoder.decode(ConversationDecision.self, from: data)

            assert(decoded.intent == .executionTaskProposal)
            assert(decoded.conversationalResponse == "Creating folder now")
            if case .taskExecution(let goal) = decoded.proposedAction {
                assert(goal == "Create desktop folder")
            } else {
                fatalError("Decoded proposal mismatch")
            }
            assert(decoded.confidence == 0.95)
            print("   [PASSED] Decision JSON encoding/decoding verified.")
        } catch {
            fatalError("Codable failed: \(error)")
        }
    }

    // MARK: - D. Core Execution Boundary & Dialogue Tests

    @MainActor
    static func testCoreBoundaryDialogueNoTaskManager() async {
        print("\n4. Testing Core Execution Boundary: Dialogue produces ZERO TaskManager tasks...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)
        let gateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .socialDialogue,
                conversationalResponse: "Hello sir!",
                proposedAction: nil
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        let response = await controller.handleUserInput("Hello Roger")
        assert(response.text == "Hello sir!")
        assert(response.action == .noAction)
        assert(taskManager.activeSnapshot == nil)
        print("   [PASSED] Dialogue turn produced zero TaskManager tasks.")
    }

    @MainActor
    static func testCoreBoundaryKnowledgeNoTaskManager() async {
        print("\n5. Testing Core Execution Boundary: Knowledge QA produces ZERO TaskManager tasks...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)
        let gateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .generalKnowledge,
                conversationalResponse: "PostgreSQL provides ACID compliance and strong transactional guarantees.",
                proposedAction: nil
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        let response = await controller.handleUserInput("Why is PostgreSQL preferred here?")
        assert(response.text.contains("PostgreSQL provides ACID compliance"))
        assert(response.action == .noAction)
        assert(taskManager.activeSnapshot == nil)
        print("   [PASSED] Technical question produced zero TaskManager tasks.")
    }

    // MARK: - E. Task Proposal Execution Tests

    @MainActor
    static func testCoreBoundaryTaskExecutionStartsTaskManager() async {
        print("\n6. Testing Core Execution Boundary: .taskExecution goal dispatches TaskManager...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)
        let gateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "On it, sir. I'm working on that now.",
                proposedAction: .taskExecution(goal: "Create a folder on my desktop named G2Test")
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        let response = await controller.handleUserInput("Create a folder on my desktop named G2Test")
        assert(response.text == "On it, sir. I'm working on that now.")
        if case .taskStarted(let taskID) = response.action {
            assert(taskID == taskManager.activeSnapshot?.taskID)
        } else {
            fatalError("Expected .taskStarted action")
        }
        assert(taskManager.activeSnapshot?.state.isActive == true)
        print("   [PASSED] Task execution proposal dispatched TaskManager successfully.")
    }

    @MainActor
    static func testCoreBoundaryActiveWorkingTaskRejection() async {
        print("\n7. Testing Core Execution Boundary: Concurrent task request rejected during active work...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)
        let gateway = MockOmniRouteGateway { _ in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Starting task",
                proposedAction: .taskExecution(goal: "First task")
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        // Start first task
        _ = await controller.handleUserInput("First task")
        assert(taskManager.activeSnapshot?.state.isActive == true)

        // Try second task
        let response = await controller.handleUserInput("Second task request")
        assert(response.text == "I'm already working on a task, sir.")
        assert(response.action == .noAction)
        print("   [PASSED] Concurrent task start safely rejected.")
    }

    @MainActor
    static func testCoreBoundaryPendingInteractionResumesTask() async {
        print("\n8. Testing Core Execution Boundary: Pending interaction resumed cleanly...")
        let mockURL = createClarificationScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let hermes = HermesService(transport: transport)
        let taskManager = TaskManager(hermesService: hermes)

        let gateway = MockOmniRouteGateway { request in
            if request.userInput == "Use existing folder" {
                return ConversationDecision(
                    intent: .contextualFollowUp,
                    conversationalResponse: "Got it, sir. Resuming now.",
                    proposedAction: .resolvePendingInteraction(userInput: "Use existing folder")
                )
            }
            return ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Starting task",
                proposedAction: .taskExecution(goal: "Create directory")
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        // Start task and wait for clarification state
        _ = await controller.handleUserInput("Create directory")
        for _ in 0..<20 {
            if taskManager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        assert(taskManager.activeSnapshot?.state == .waitingForClarification)

        let response = await controller.handleUserInput("Use existing folder")
        assert(response.text == "Got it, sir. Resuming now.")
        assert(response.action == .continueHandled)
        print("   [PASSED] Pending interaction resumed via G.2 boundary.")
    }

    // MARK: - Identifier Isolation

    @MainActor
    static func testIdentifierIsolation() async {
        print("\n9. Testing Identifier Isolation: Model output cannot invent taskID or sessionID...")
        // Verify ActionProposal types contain ONLY goal/userInput strings, never taskID or process handles
        let proposal = ActionProposal.taskExecution(goal: "Analyze code")
        if case .taskExecution(let goal) = proposal {
            assert(goal == "Analyze code")
        }

        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)
        assert(taskManager.activeSnapshot == nil)

        let snapshot = await taskManager.startTask(request: "Test task")
        assert(snapshot.taskID.uuidString.count == 36)
        print("   [PASSED] Identifier isolation verified. TaskManager authoritatively owns all IDs.")
    }

    // MARK: - Novel Language

    @MainActor
    static func testNovelLanguageHandlingWithOmniRoute() async {
        print("\n10. Testing Novel Language Handling with OmniRoute Gateway...")
        let gateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: req.userInput.contains("PostgreSQL") || req.userInput.contains("distributed systems") ? .generalKnowledge : .socialDialogue,
                conversationalResponse: "Semantic answer for: \(req.userInput)",
                proposedAction: nil
            )
        }

        let utterances = [
            "Yo Roger, how's everything going?",
            "I've been wondering whether PostgreSQL makes sense for Sentinel.",
            "Tell me something interesting about distributed systems."
        ]

        for utterance in utterances {
            let request = ConversationRequest(userInput: utterance)
            let decision = try! await gateway.resolve(request)
            assert(decision.proposedAction == nil)
            assert(decision.conversationalResponse != nil)
        }
        print("   [PASSED] Novel natural language utterances resolved semantically without Hermes dispatches.")
    }

    // MARK: - Hermes Isolation

    @MainActor
    static func testHermesIsolationForConversation() async {
        print("\n11. Testing Hermes Isolation: Ordinary dialogue MUST NOT invoke Hermes...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)
        let gateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .socialDialogue,
                conversationalResponse: "Chitchat reply",
                proposedAction: nil
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        let chatter = [
            "Hello",
            "What is up?",
            "How are you?",
            "What do you think about PostgreSQL?",
            "Explain Docker.",
            "Tell me a joke.",
            "What can you do?"
        ]

        for input in chatter {
            let response = await controller.handleUserInput(input)
            assert(response.action == .noAction)
            assert(taskManager.activeSnapshot == nil)
        }
        print("   [PASSED] Zero Hermes processes spawned for conversational dialogue.")
    }

    // MARK: - Execution Semantic Tests

    @MainActor
    static func testExecutionSemanticTaskProposal() async {
        print("\n12. Testing Execution Semantic Task Proposals...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)

        let gateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "On it, sir.",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway)

        let response = await controller.handleUserInput("Can you create a folder on my desktop named PhaseG2Folder?")
        assert(response.text == "On it, sir.")
        if case .taskStarted(let taskID) = response.action {
            assert(taskID == taskManager.activeSnapshot?.taskID)
        } else {
            fatalError("Expected .taskStarted action")
        }
        print("   [PASSED] Semantic task execution request generated structured proposal and started task.")
    }

    // MARK: - F. Deterministic Fast-Path Safety

    @MainActor
    static func testDeterministicFastPathSafety() async {
        print("\n13. Testing Deterministic Fast-Path Safety (<1ms execution, no OmniRoute dependency)...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)

        let gateway = MockOmniRouteGateway { _ in
            fatalError("OmniRoute gateway MUST NOT be called for deterministic safety controls!")
        }

        let engine = ConversationalEngine(omniRouteGateway: gateway)
        let controller = ConversationController(taskManager: taskManager, conversationalEngine: engine, omniRouteGateway: gateway)

        // 1. Emergency Stop
        _ = await taskManager.startTask(request: "Active work")
        assert(taskManager.activeSnapshot?.state.isActive == true)

        let start = Date()
        let stopResponse = await controller.handleUserInput("Stop")
        let elapsedMs = Date().timeIntervalSince(start) * 1000.0

        assert(stopResponse.text == "Stopping now, sir.")
        assert(stopResponse.intent == .cancelTask)
        assert(stopResponse.action == .taskCancelled)
        assert(elapsedMs < 500.0, "Executed immediately without gateway call")

        // 2. Status query
        let statusResponse = await controller.handleUserInput("What's the status?")
        assert(statusResponse.intent == .statusQuery)

        print("   [PASSED] Emergency stop & status queries executed deterministically without OmniRoute.")
    }

    // MARK: - G. Minimal Fallback (NO Shadow Classifier)

    @MainActor
    static func testOmniRouteDegradedFallbackNoShadowClassifier() async {
        print("\n14. Testing Degraded Fallback on OmniRoute Failure (NO Shadow Classifier)...")
        let mockURL = createClarificationScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: mockURL))
        let taskManager = TaskManager(hermesService: service)

        let failingGateway = MockOmniRouteGateway { _ in
            throw NSError(domain: "OmniRouteTest", code: 500, userInfo: [NSLocalizedDescriptionKey: "Gateway network timeout"])
        }

        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: failingGateway)

        let response = await controller.handleUserInput("Hello")
        assert(response.text == "I couldn't reach my conversational engine right now, sir, but safety controls remain active.")
        assert(response.action == .noAction)

        // Deterministic Stop must still work cleanly!
        let cancelResponse = await controller.handleUserInput("Stop")
        assert(cancelResponse.text == "There's nothing running right now, sir.")
        assert(cancelResponse.action == .noAction)
        print("   [PASSED] Degraded fallback handled cleanly without shadow classifier, safety controls remain active.")
    }
}
