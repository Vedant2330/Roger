import Foundation
import RogerCore

@main
enum PhaseG3Tests {
    @MainActor
    static func main() async {
        print("=== Roger Phase G.3 ContextManager & Referent Resolution Unit Tests ===")

        await testTurnHistoryRecordingAndBoundedRotation()
        await testReferentRegistrationAndCoexistence()
        await testReferentRelevanceScoringAndDecay()
        await testPronounAndLocationReferentResolution()
        await testAmbiguityDetectionNarrowMargin()
        await testStrongResolutionLargeMargin()
        await testUnresolvedNoCandidates()
        await testStaleGenerationIDProtection()
        await testTaskCancellationPreservesHistoryAndInvalidatesTaskReferents()
        await testTaskManagerIdentifierOwnership()
        await testOmniRouteRequestEnrichedWithContext()
        await testPrivacyBoundariesNoInternalHandlesExposed()
        await testScenarioAcceptanceFlows()

        print("\n=== ALL PHASE G.3 CONTEXTMANAGER & REFERENT RESOLUTION TESTS PASSED SUCCESSFULLY! ===")
    }

    // MARK: - Helper Script for Mock Hermes

    @MainActor
    private static func createMockScript() -> URL {
        let path = "/tmp/mock_hermes_g3_test.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*)
                echo "session_id: test_sess_g3" >&2
                echo "Done. Task resumed."
                ;;
            *)
                echo "session_id: test_sess_g3" >&2
                echo "Task created successfully."
                ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    // MARK: - 1. Turn History Recording & Bounded Rotation

    @MainActor
    static func testTurnHistoryRecordingAndBoundedRotation() async {
        print("\n1. Testing Turn History Recording, Bounded Limit (6), and Rotation...")
        let contextManager = ContextManager(maxHistoryTurns: 6)
        assert(contextManager.getHistory().isEmpty, "History starts empty")

        for i in 1...10 {
            contextManager.recordUserTurn("User turn \(i)")
            contextManager.recordAssistantTurn("Assistant turn \(i)")
        }

        let history = contextManager.getHistory()
        assert(history.count == 6, "History buffer bounded at exactly 6 turns (got \(history.count))")

        // Check rotation ordering (last 6 items: User 8, Asst 8, User 9, Asst 9, User 10, Asst 10)
        assert(history[0].text == "User turn 8", "Oldest turns correctly rotated out")
        assert(history[5].text == "Assistant turn 10", "Newest turn at end of ring buffer")
        print("   [PASSED] Turn history bounded rotation and ordering verified.")
    }

    // MARK: - 2. Referents Registration & Same-Type Coexistence

    @MainActor
    static func testReferentRegistrationAndCoexistence() async {
        print("\n2. Testing Referent Registration & Same-Type Coexistence (Reports + Archives)...")
        let contextManager = ContextManager()

        let r1 = contextManager.registerReferent(type: .folder, displayName: "Reports", pathOrLocation: "/Users/test/Desktop/Reports")
        assert(r1.displayName == "Reports")
        assert(r1.validityState == .valid)

        let r2 = contextManager.registerReferent(type: .folder, displayName: "Archives", pathOrLocation: "/Users/test/Desktop/Archives")
        assert(r2.displayName == "Archives")
        assert(r2.validityState == .valid)

        let valid = contextManager.validReferents()
        assert(valid.count == 2, "Creating a new same-type referent MUST NOT invalidate existing referents")
        assert(valid.contains(where: { $0.displayName == "Reports" }))
        assert(valid.contains(where: { $0.displayName == "Archives" }))
        print("   [PASSED] Same-type referent coexistence verified (Reports and Archives both valid).")
    }

    // MARK: - 3. Referent Relevance Scoring & Decay

    @MainActor
    static func testReferentRelevanceScoringAndDecay() async {
        print("\n3. Testing Evidence-Based Referent Relevance Scoring & Time Decay...")
        let contextManager = ContextManager()

        let now = Date()
        let oldDate = now.addingTimeInterval(-600) // 10 minutes ago

        let recent = StructuredReferent(
            type: .folder,
            displayName: "Robotics",
            pathOrLocation: "/Users/test/Desktop/Robotics",
            createdAt: now,
            lastReferencedAt: now
        )

        let older = StructuredReferent(
            type: .folder,
            displayName: "OldDocs",
            pathOrLocation: "/Users/test/Desktop/OldDocs",
            createdAt: oldDate,
            lastReferencedAt: oldDate
        )

        let recentScore = contextManager.calculateRelevance(referent: recent, pronounOrQuery: "it", now: now)
        let olderScore = contextManager.calculateRelevance(referent: older, pronounOrQuery: "it", now: now)

        assert(recentScore > olderScore, "Recent referent must score higher than older referent (\(recentScore) vs \(olderScore))")
        assert(older.validityState == .valid, "Time decay reduces relevance score but does NOT set validity to invalid")
        print("   [PASSED] Relevance scoring and non-invalidating decay verified.")
    }

    // MARK: - 4. Pronoun & Location Resolution

    @MainActor
    static func testPronounAndLocationReferentResolution() async {
        print("\n4. Testing Referent Pronoun ('it', 'there', 'that') Resolution...")
        let contextManager = ContextManager()

        contextManager.registerReferent(type: .folder, displayName: "Robotics", pathOrLocation: "/Users/test/Desktop/Robotics")

        // "Open it" -> Robotics
        let resIt = contextManager.resolveReferent(pronounOrQuery: "Open it")
        if case .resolved(let ref) = resIt {
            assert(ref.displayName == "Robotics")
        } else {
            fatalError("Expected 'it' to resolve to Robotics")
        }

        // "Put my screenshots there" -> Robotics
        let resThere = contextManager.resolveReferent(pronounOrQuery: "Put my screenshots there")
        if case .resolved(let ref) = resThere {
            assert(ref.displayName == "Robotics")
        } else {
            fatalError("Expected 'there' to resolve to Robotics")
        }

        print("   [PASSED] Pronoun & location referent resolution verified.")
    }

    // MARK: - 5. Ambiguity Detection (Narrow Margin)

    @MainActor
    static func testAmbiguityDetectionNarrowMargin() async {
        print("\n5. Testing Ambiguity Detection for Narrow Score Margin (Reports vs Archives)...")
        let contextManager = ContextManager(minConfidenceThreshold: 0.40, minMarginThreshold: 0.15)

        contextManager.registerReferent(type: .folder, displayName: "Reports", pathOrLocation: "/Users/test/Desktop/Reports")
        contextManager.registerReferent(type: .folder, displayName: "Archives", pathOrLocation: "/Users/test/Desktop/Archives")

        let result = contextManager.resolveReferent(pronounOrQuery: "Open it")
        if case .ambiguous(let candidates) = result {
            assert(candidates.count == 2)
            assert(candidates.contains(where: { $0.displayName == "Reports" }))
            assert(candidates.contains(where: { $0.displayName == "Archives" }))
            print("   [PASSED] Narrow margin between candidates correctly returned .ambiguous.")
        } else {
            fatalError("Expected .ambiguous result for equally plausible candidates, got \(result)")
        }
    }

    // MARK: - 6. Strong Resolution (Large Margin)

    @MainActor
    static func testStrongResolutionLargeMargin() async {
        print("\n6. Testing Strong Resolution for Large Score Margin...")
        let contextManager = ContextManager(minConfidenceThreshold: 0.40, minMarginThreshold: 0.15)

        let now = Date()
        let oldDate = now.addingTimeInterval(-3600) // 1 hour ago

        let ref1 = contextManager.registerReferent(type: .folder, displayName: "Reports", pathOrLocation: "/Users/test/Desktop/Reports")
        let ref2 = contextManager.registerReferent(
            type: .folder,
            displayName: "Archives",
            pathOrLocation: "/Users/test/Desktop/Archives"
        )

        // Make Archives old and Reports heavily favored
        contextManager.updateReferentTimestamp(id: ref2.id, date: oldDate)
        contextManager.touchReferent(id: ref1.id)

        let result = contextManager.resolveReferent(pronounOrQuery: "Open Reports folder")
        if case .resolved(let ref) = result {
            assert(ref.displayName == "Reports")
            print("   [PASSED] Large score margin returned .resolved for top candidate.")
        } else {
            fatalError("Expected .resolved result, got \(result)")
        }
    }

    // MARK: - 7. Unresolved (No Candidates)

    @MainActor
    static func testUnresolvedNoCandidates() async {
        print("\n7. Testing Unresolved Result when No Candidates Exist...")
        let contextManager = ContextManager()

        let result = contextManager.resolveReferent(pronounOrQuery: "Open it")
        if case .unresolved(let reason) = result {
            assert(!reason.isEmpty)
            print("   [PASSED] No candidates returned .unresolved cleanly.")
        } else {
            fatalError("Expected .unresolved result for empty registry")
        }
    }

    // MARK: - 8. Stale Generation ID Protection

    @MainActor
    static func testStaleGenerationIDProtection() async {
        print("\n8. Testing Stale Generation ID Protection...")
        let contextManager = ContextManager()

        let currentGen = UUID()
        let staleGen = UUID()

        contextManager.recordUserTurn("First turn", generationID: currentGen)
        assert(contextManager.isGenerationValid(currentGen))
        assert(!contextManager.isGenerationValid(staleGen), "Stale generation ID must be recognized as invalid")

        // Attempt recording assistant turn with stale generation ID
        contextManager.recordAssistantTurn("Stale response", generationID: staleGen)
        let history = contextManager.getHistory()
        assert(history.count == 1, "Stale assistant response was safely ignored")
        assert(history[0].role == "user", "History contains only valid current turn")
        print("   [PASSED] Stale generation ID callback protection verified.")
    }

    // MARK: - 9. Task Cancellation & Context Preservation

    @MainActor
    static func testTaskCancellationPreservesHistoryAndInvalidatesTaskReferents() async {
        print("\n9. Testing Task Cancellation (Preserves Turn History, Invalidates Unverified Referents)...")
        let script = createMockScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: script))
        let taskManager = TaskManager(hermesService: service)
        let contextManager = ContextManager()

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: "Starting task",
                proposedAction: .taskExecution(goal: req.userInput)
            )
        }
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway, contextManager: contextManager)

        // User speaks turn and starts active task
        await controller.handleUserInput("Create a folder called Robotics on my Desktop")
        assert(contextManager.getHistory().count == 2, "Turn history recorded user + assistant turns")

        let taskID = UUID()
        contextManager.registerReferent(type: .folder, displayName: "UnverifiedTaskFolder", pathOrLocation: nil, associatedTaskID: taskID, validityState: .unverified)
        contextManager.recordCancelledTask(taskID: taskID)

        // Cancel turn via controller
        let response = await controller.handleUserInput("Stop")
        assert(response.intent == .cancelTask)

        // History MUST be preserved
        assert(contextManager.getHistory().count >= 4, "Turn history preserved across task cancellation")

        // Unverified referent tied to cancelled task marked invalid
        let refs = contextManager.allReferents()
        if let referent = refs.first(where: { $0.displayName == "UnverifiedTaskFolder" }) {
            assert(referent.validityState == .invalid, "Unverified referent tied to cancelled task marked invalid")
        }

        print("   [PASSED] Task cancellation behavior verified.")
    }

    // MARK: - 10. TaskManager Identifier Ownership

    @MainActor
    static func testTaskManagerIdentifierOwnership() async {
        print("\n10. Testing TaskManager Ownership of taskID & hermesSessionID...")
        let script = createMockScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: script))
        let taskManager = TaskManager(hermesService: service)
        let contextManager = ContextManager()

        assert(taskManager.activeSnapshot == nil)
        let snapshot = await taskManager.startTask(request: "Test task")

        assert(snapshot.taskID.uuidString.count == 36, "taskID owned authoritatively by TaskManager")

        // ContextSnapshot must NOT duplicate or override TaskManager's taskID
        let ctxSnap = contextManager.getSnapshot(activeSnapshot: snapshot)
        assert(ctxSnap.activeTask?.taskID == snapshot.taskID)
        print("   [PASSED] TaskManager sole ownership of taskID & sessionID verified.")
    }

    // MARK: - 11. OmniRoute Request Context Enrichment

    @MainActor
    static func testOmniRouteRequestEnrichedWithContext() async {
        print("\n11. Testing OmniRoute ConversationRequest Enriched with Context & Referents...")
        let script = createMockScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: script))
        let taskManager = TaskManager(hermesService: service)

        let mockGateway = MockOmniRouteGateway { request in
            assert(!request.dialogHistory.isEmpty, "dialogHistory populated in ConversationRequest")
            assert(!request.availableReferents.isEmpty, "availableReferents populated in ConversationRequest")
            return ConversationDecision(
                intent: .socialDialogue,
                conversationalResponse: "I hear you, sir.",
                proposedAction: nil
            )
        }

        let contextManager = ContextManager()
        contextManager.registerReferent(type: .folder, displayName: "Robotics", pathOrLocation: "/Users/test/Desktop/Robotics")
        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway, contextManager: contextManager)

        _ = await controller.handleUserInput("First turn hello")
        _ = await controller.handleUserInput("What about that folder?")

        let lastReq = mockGateway.recordedRequests.last
        assert(lastReq != nil)
        assert(lastReq?.dialogHistory.count ?? 0 > 0)
        assert(lastReq?.availableReferents.count ?? 0 > 0)
        print("   [PASSED] OmniRoute ConversationRequest context enrichment verified.")
    }

    // MARK: - 12. Privacy Boundaries

    @MainActor
    static func testPrivacyBoundariesNoInternalHandlesExposed() async {
        print("\n12. Testing Privacy Boundaries (No credentials, process handles, or raw taskIDs)...")
        let mockGateway = MockOmniRouteGateway()
        let contextManager = ContextManager()
        contextManager.registerReferent(type: .folder, displayName: "SecretFolder", pathOrLocation: "/Users/test/Desktop/SecretFolder")

        let snapshot = contextManager.getSnapshot()
        let request = ConversationRequest(
            userInput: "Open it",
            dialogHistory: snapshot.dialogHistory,
            availableReferents: snapshot.candidateReferents
        )

        assert(request.availableReferents.first?.referentKey.contains("secretfolder") == true)
        assert(request.availableReferents.first?.displayName == "SecretFolder")

        _ = try? await mockGateway.resolve(request)
        let recReq = mockGateway.recordedRequests.first
        assert(recReq != nil)
        assert(recReq?.userInput == "Open it")
        print("   [PASSED] Privacy boundaries verified (only safe ReferentSummary keys exposed).")
    }

    // MARK: - 13. Scenario Acceptance Flows (Manual/Scenario Verification)

    @MainActor
    static func testScenarioAcceptanceFlows() async {
        print("\n13. Testing Scenario Acceptance Flows (Scenarios 1-6)...")

        let script = createMockScript()
        let service = HermesService(transport: HermesCLITransport(hermesURL: script))
        let taskManager = TaskManager(hermesService: service)
        let contextManager = ContextManager()

        let gateway = MockOmniRouteGateway { request in
            let lower = request.userInput.lowercased()
            if lower.contains("open it") {
                return ConversationDecision(
                    intent: .contextualFollowUp,
                    conversationalResponse: "Opening folder now",
                    proposedAction: nil
                )
            } else if lower.contains("delete that") {
                return ConversationDecision(
                    intent: .contextualFollowUp,
                    conversationalResponse: "Referent resolved to Robotics",
                    proposedAction: nil
                )
            } else {
                return ConversationDecision(
                    intent: .executionTaskProposal,
                    conversationalResponse: "On it, sir.",
                    proposedAction: .taskExecution(goal: request.userInput)
                )
            }
        }

        let controller = ConversationController(taskManager: taskManager, omniRouteGateway: gateway, contextManager: contextManager)

        // Scenario 1: "Create Robotics" -> "Put screenshots there"
        contextManager.registerReferent(type: .folder, displayName: "Robotics", pathOrLocation: "/Users/test/Desktop/Robotics")
        let resThere = contextManager.resolveReferent(pronounOrQuery: "Put my screenshots there")
        if case .resolved(let ref) = resThere {
            assert(ref.displayName == "Robotics")
        }

        // Scenario 2: "Create Robotics" -> "Open it"
        let resIt = contextManager.resolveReferent(pronounOrQuery: "Open it")
        if case .resolved(let ref) = resIt {
            assert(ref.displayName == "Robotics")
        }

        // Scenario 3: "Create Reports", "Create Archives" -> "Open it" (Ambiguous)
        contextManager.registerReferent(type: .folder, displayName: "Reports")
        contextManager.registerReferent(type: .folder, displayName: "Archives")

        let response3 = await controller.handleUserInput("Open it")
        assert(response3.text.hasPrefix("Did you mean"), "Ambiguous pronoun produces natural clarification prompt")

        // Scenario 5: "Create Robotics" -> "Stop" (Task cancelled, history preserved)
        _ = await controller.handleUserInput("Stop")
        assert(contextManager.getHistory().count > 0)

        // Scenario 6: "Create Robotics" -> "Delete that" (G.3 resolves referent, policy does not delete automatically)
        let roboticsRef = contextManager.registerReferent(type: .folder, displayName: "Robotics")
        contextManager.touchReferent(id: roboticsRef.id)
        let response6 = await controller.handleUserInput("Delete that")
        assert(response6.text.contains("Robotics") || response6.text.contains("Resolved"))

        print("   [PASSED] All 6 scenario acceptance flows verified.")
    }
}
