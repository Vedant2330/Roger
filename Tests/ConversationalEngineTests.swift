import Foundation
import RogerCore

@main
struct ConversationalEngineTests {
    @MainActor
    static func main() async {
        print("=== Roger Phase G.1 Conversational Turn Ownership Unit Tests ===")

        let mockGateway = MockOmniRouteGateway { req in
            let lower = req.userInput.lowercased()
            if lower.contains("stop") || lower.contains("cancel") {
                return ConversationDecision(intent: .cancellationRequest, conversationalResponse: "Stopping now, sir.", proposedAction: nil)
            } else if lower.contains("folder") || lower.contains("screenshots") || lower.contains("organize") {
                return ConversationDecision(intent: .executionTaskProposal, conversationalResponse: "On it, sir. I'm working on that now.", proposedAction: .taskExecution(goal: req.userInput))
            } else if lower.contains("docker") {
                return ConversationDecision(intent: .generalKnowledge, conversationalResponse: "Docker is a containerization platform.", proposedAction: nil)
            } else if lower.contains("fix it") || lower.contains("open it") || lower.contains("delete it") || lower.contains("do that") || lower.contains("change it") || lower.contains("remove that") {
                return ConversationDecision(intent: .contextualFollowUp, conversationalResponse: "I understand you're referring to that, sir, but contextual referent resolution is not enabled yet.", proposedAction: nil)
            } else {
                return ConversationDecision(intent: .socialDialogue, conversationalResponse: "Hello sir, how can I help you today?", proposedAction: nil)
            }
        }

        let engine = ConversationalEngine(omniRouteGateway: mockGateway)

        // 1. Test "Great Roger" -> social acknowledgement via OmniRoute
        print("1. Testing 'Great Roger' -> social acknowledgement...")
        let outcome1 = await engine.resolveTurn(input: "Great Roger", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome1 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 2. Test "Great" -> social acknowledgement via OmniRoute
        print("2. Testing 'Great' -> social acknowledgement...")
        let outcome2 = await engine.resolveTurn(input: "Great", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome2 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 3. Test "Thanks" -> social acknowledgement via OmniRoute
        print("3. Testing 'Thanks' -> social acknowledgement...")
        let outcome3 = await engine.resolveTurn(input: "Thanks", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome3 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 4. Test "Awesome" -> social acknowledgement via OmniRoute
        print("4. Testing 'Awesome' -> social acknowledgement...")
        let outcome4 = await engine.resolveTurn(input: "Awesome", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome4 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 5. Test "Cool" -> social acknowledgement via OmniRoute
        print("5. Testing 'Cool' -> social acknowledgement...")
        let outcome5 = await engine.resolveTurn(input: "Cool", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome5 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 6. Test "Perfect" -> social acknowledgement via OmniRoute
        print("6. Testing 'Perfect' -> social acknowledgement...")
        let outcome6 = await engine.resolveTurn(input: "Perfect", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome6 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 7. Test "Okay" -> social acknowledgement via OmniRoute
        print("7. Testing 'Okay' -> social acknowledgement...")
        let outcome7 = await engine.resolveTurn(input: "Okay", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome7 {
            assert(d.intent == .socialDialogue)
        } else {
            fatalError("Expected .omniRouteDecision with .socialDialogue")
        }
        print("   [PASSED]")

        // 8. Test Social Acknowledgement does NOT invoke Hermes
        print("8. Testing Social Acknowledgement does NOT invoke Hermes...")
        let mockHermes = createMockHermesService()
        let manager = TaskManager(hermesService: mockHermes)
        let controller = ConversationController(taskManager: manager, omniRouteGateway: mockGateway)

        let resp8 = await controller.handleUserInput("Great Roger")
        assert(resp8.action == .noAction, "Action must be .noAction for social acknowledgement")
        assert(manager.activeSnapshot == nil, "Zero Hermes tasks created")
        assert(resp8.text.contains("help") || resp8.text.contains("welcome") || resp8.text.contains("operating") || resp8.text.contains("Hello"), "Spoken response is natural social reply")
        print("   [PASSED]")

        // 9. Test "Stop" -> cancellation
        print("9. Testing 'Stop' -> cancellation...")
        let outcome9 = await engine.resolveTurn(input: "Stop", activeSnapshot: nil)
        assert(outcome9 == .cancellation)
        print("   [PASSED]")

        // 10. Test Cancellation overrides clarification
        print("10. Testing Cancellation overrides clarification...")
        let clarifySnap = createMockSnapshot(state: .waitingForClarification)
        let outcome10 = await engine.resolveTurn(input: "Stop", activeSnapshot: clarifySnap)
        assert(outcome10 == .cancellation, "Cancellation must take precedence over waitingForClarification")
        print("    [PASSED]")

        // 11. Test Cancellation overrides confirmation
        print("11. Testing Cancellation overrides confirmation...")
        let confirmSnap = createMockSnapshot(state: .waitingForConfirmation)
        let outcome11 = await engine.resolveTurn(input: "Cancel", activeSnapshot: confirmSnap)
        assert(outcome11 == .cancellation, "Cancellation must take precedence over waitingForConfirmation")
        print("    [PASSED]")

        // 12. Test Cancellation overrides permission waiting
        print("12. Testing Cancellation overrides permission waiting...")
        let permSnap = createMockSnapshot(state: .waitingForPermission)
        let outcome12 = await engine.resolveTurn(input: "Emergency stop", activeSnapshot: permSnap)
        assert(outcome12 == .cancellation, "Cancellation must take precedence over waitingForPermission")
        print("    [PASSED]")

        // 13. Test Status query remains local
        print("13. Testing Status query remains local...")
        let outcome13 = await engine.resolveTurn(input: "What's the status?", activeSnapshot: nil)
        assert(outcome13 == .statusResponse)
        print("    [PASSED]")

        // 14. Test Status query does not invoke Hermes
        print("14. Testing Status query does not invoke Hermes...")
        let resp14 = await controller.handleUserInput("What's the status?")
        assert(resp14.action == .statusAnswered)
        assert(manager.activeSnapshot == nil, "No Hermes task created on status query")
        print("    [PASSED]")

        // 15. Test Clarification answer routes to existing task
        print("15. Testing Clarification answer routes to existing task...")
        let outcome15 = await engine.resolveTurn(input: "Desktop", activeSnapshot: clarifySnap)
        assert(outcome15 == .clarificationAnswer(text: "Desktop"))
        print("    [PASSED]")

        // 16. Test Clarification answer does not create new taskID
        print("16. Testing Clarification answer preserves taskID...")
        let mockResumingScript = createResumingMockScript()
        let resTransport = HermesCLITransport(hermesURL: mockResumingScript)
        let resHermes = HermesService(transport: resTransport)
        let resManager = TaskManager(hermesService: resHermes)
        let resController = ConversationController(taskManager: resManager, omniRouteGateway: mockGateway)

        _ = await resController.handleUserInput("Organize")
        for _ in 0..<20 {
            if resManager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let initialTaskID = resManager.activeSnapshot?.taskID

        let clarifyResp = await resController.handleUserInput("Desktop")
        assert(clarifyResp.snapshot?.taskID == initialTaskID, "TaskID preserved across clarification resume")
        print("    [PASSED]")

        // 17. Test Confirmation "Yes" approves
        print("17. Testing Confirmation 'Yes' approves...")
        let outcome17 = await engine.resolveTurn(input: "Yes, go ahead", activeSnapshot: confirmSnap)
        assert(outcome17 == .confirmationAnswer(approved: true))
        print("    [PASSED]")

        // 18. Test Confirmation "No" rejects
        print("18. Testing Confirmation 'No' rejects...")
        let outcome18 = await engine.resolveTurn(input: "No, don't do it", activeSnapshot: confirmSnap)
        assert(outcome18 == .confirmationAnswer(approved: false))
        print("    [PASSED]")

        // 19. Test Ambiguous confirmation never approves
        print("19. Testing Ambiguous confirmation never approves...")
        let outcome19 = await engine.resolveTurn(input: "Maybe later", activeSnapshot: confirmSnap)
        assert(outcome19 == .confirmationAmbiguous, "Ambiguous input must NEVER approve destructive actions")
        print("    [PASSED]")

        // 20. Test Permission answer routes correctly
        print("20. Testing Permission answer routes correctly...")
        let outcome20 = await engine.resolveTurn(input: "Retry", activeSnapshot: permSnap)
        assert(outcome20 == .permissionAnswer(retry: true))
        print("    [PASSED]")

        // 21. Test Explicit task request creates new task proposal via OmniRoute
        print("21. Testing Explicit task request creates new task proposal...")
        let outcome21 = await engine.resolveTurn(input: "Create a folder on my desktop", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome21 {
            assert(d.intent == .executionTaskProposal)
            if case .taskExecution(let goal) = d.proposedAction {
                assert(goal.contains("folder"))
            } else {
                fatalError("Expected .taskExecution proposal")
            }
        } else {
            fatalError("Expected .omniRouteDecision")
        }
        print("    [PASSED]")

        // 22. Test General conversation does NOT create Hermes task
        print("22. Testing General conversation does NOT create Hermes task...")
        let outcome22 = await engine.resolveTurn(input: "What is Docker?", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome22 {
            assert(d.intent == .generalKnowledge)
        } else {
            fatalError("Expected .omniRouteDecision with .generalKnowledge")
        }

        let resp22 = await controller.handleUserInput("What is Docker?")
        assert(resp22.action == .noAction, "Action must be .noAction for general conversation")
        assert(manager.activeSnapshot == nil, "Zero Hermes tasks created for general conversation")
        print("    [PASSED]")

        // 23. Test Ambiguous request does NOT create Hermes task
        print("23. Testing Ambiguous request does NOT create Hermes task...")
        let outcome23 = await engine.resolveTurn(input: "something random 12345", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome23 {
            assert(d.intent == .socialDialogue || d.intent == .generalKnowledge || d.intent == .ambiguousQuery)
        }

        let resp23 = await controller.handleUserInput("something random 12345")
        assert(resp23.action == .noAction, "Action must be .noAction for ambiguous input")
        assert(manager.activeSnapshot == nil, "Zero Hermes tasks created for ambiguous input")
        print("    [PASSED]")

        // 24. Test "Fix it" is recognized as contextual follow-up candidate
        print("24. Testing 'Fix it' is recognized as contextual follow-up candidate...")
        let outcome24 = await engine.resolveTurn(input: "Fix it", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome24 {
            assert(d.intent == .contextualFollowUp)
        }
        print("    [PASSED]")

        // 25. Test "Open it" is recognized as contextual follow-up candidate
        print("25. Testing 'Open it' is recognized as contextual follow-up candidate...")
        let outcome25 = await engine.resolveTurn(input: "Open it", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome25 {
            assert(d.intent == .contextualFollowUp)
        }
        print("    [PASSED]")

        // 26. Test Existing generationID remains correct
        print("26. Testing Existing generationID remains correct...")
        let genID = UUID()
        let resp26 = await controller.handleUserInput("Organize screenshots", generationID: genID)
        assert(resp26.snapshot?.generationID == genID)
        print("    [PASSED]")

        // 27. Test Existing taskID remains correct
        print("27. Testing Existing taskID remains correct...")
        assert(resp26.snapshot?.taskID != nil)
        print("    [PASSED]")

        // 28. Test Existing Hermes session ID remains correct
        print("28. Testing Existing Hermes session ID remains correct...")
        assert(clarifyResp.snapshot?.hermesSessionID != nil)
        print("    [PASSED]")
        fflush(stdout)

        // 29. Test Existing Phase D tests remain green
        print("29. Testing IntentRouter backward compatibility...")
        let legacyIntent = IntentRouter.classify("stop")
        assert(legacyIntent == .cancelTask)
        print("    [PASSED]")

        // 30. Test InteractionClassifier backward compatibility
        print("30. Testing InteractionClassifier backward compatibility...")
        let interaction = InteractionClassifier.classify("Which folder should I use?")
        assert(interaction == .clarificationRequested(prompt: "Which folder should I use?"))
        print("    [PASSED]")

        // 31. Regression Test: "Create a folder on my desktop." -> newTask
        print("31. Regression Test: 'Create a folder on my desktop.' -> newTask...")
        let outcome31 = await engine.resolveTurn(input: "Create a folder on my desktop.", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome31 {
            assert(d.intent == .executionTaskProposal)
        }
        print("    [PASSED]")

        // 32. Regression Test: Conversational preambles
        print("32. Regression Test: Preamble task variants...")
        let outcome32a = await engine.resolveTurn(input: "Please create a folder on my desktop.", activeSnapshot: nil)
        let outcome32b = await engine.resolveTurn(input: "Create a new folder on my desktop.", activeSnapshot: nil)
        let outcome32c = await engine.resolveTurn(input: "Can you create a folder on my desktop.", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome32a { assert(d.intent == .executionTaskProposal) }
        if case .omniRouteDecision(let d) = outcome32b { assert(d.intent == .executionTaskProposal) }
        if case .omniRouteDecision(let d) = outcome32c { assert(d.intent == .executionTaskProposal) }
        print("    [PASSED]")

        // 33. Regression Test: "What can you do?" -> generalConversation (Zero Hermes execution)
        print("33. Regression Test: 'What can you do?' -> generalConversation...")
        let outcome33 = await engine.resolveTurn(input: "What can you do?", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome33 {
            assert(d.intent == .socialDialogue || d.intent == .generalKnowledge)
        }

        let freshHermes = createMockHermesService()
        let freshManager = TaskManager(hermesService: freshHermes)
        let freshController = ConversationController(taskManager: freshManager, omniRouteGateway: mockGateway)

        let resp33 = await freshController.handleUserInput("What can you do?")
        assert(resp33.action == .noAction, "Action must be .noAction for 'What can you do?'")
        assert(freshManager.activeSnapshot == nil, "Zero TaskManager tasks created for 'What can you do?'")
        print("    [PASSED]")

        // 34. Regression Test: "Delete it now" -> contextualFollowUp (Zero deletion, Zero Hermes dispatch)
        print("34. Regression Test: 'Delete it now' -> contextualFollowUp...")
        let outcome34 = await engine.resolveTurn(input: "Delete it now", activeSnapshot: nil)
        if case .omniRouteDecision(let d) = outcome34 {
            assert(d.intent == .contextualFollowUp)
        }

        let resp34 = await freshController.handleUserInput("Delete it now")
        assert(resp34.action == .noAction, "Action must be .noAction for 'Delete it now'")
        assert(freshManager.activeSnapshot == nil, "Zero TaskManager tasks created for 'Delete it now'")
        print("    [PASSED]")

        // 35. Regression Test: Additional contextual follow-up candidates
        print("35. Regression Test: Contextual follow-up candidates...")
        let candidates = ["Open it", "Fix it", "Do that", "Change it", "Remove that"]
        for candidate in candidates {
            let o = await engine.resolveTurn(input: candidate, activeSnapshot: nil)
            if case .omniRouteDecision(let d) = o {
                assert(d.intent == .contextualFollowUp)
            }
        }
        print("    [PASSED]")

        // 36. Regression Test: Genuine continuation phrases
        print("36. Regression Test: Genuine continuation phrases...")
        let continuations = ["Continue", "Continue the task", "Keep going"]
        for c in continuations {
            let o = await engine.resolveTurn(input: c, activeSnapshot: nil)
            assert(o == .continuation, "Continuation '\(c)' must resolve to .continuation")
        }
        print("    [PASSED]")

        print("\n=== ALL PHASE G.1 CONVERSATIONAL ENGINE TESTS PASSED SUCCESSFULLY! ===")
    }

    // MARK: - Helpers

    @MainActor
    private static func createMockHermesService() -> HermesService {
        let path = "/tmp/mock_hermes_g1.sh"
        let content = "#!/bin/sh\necho 'session_id: g1_sess_100' >&2\necho 'Done.'"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: path))
        return HermesService(transport: transport)
    }

    private static func createResumingMockScript() -> URL {
        let path = "/tmp/mock_hermes_g1_res.sh"
        let content = """
        #!/bin/sh
        case "$*" in
            *"--resume"*) echo "session_id: g1_res_200" >&2; echo "Done." ;;
            *) echo "session_id: g1_res_200" >&2; echo "Which folder should I use?" ;;
        esac
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    private static func createMockSnapshot(state: TaskState) -> TaskSnapshot {
        var session = TaskSession(
            hermesSessionID: "mock_session_g1",
            originalRequest: "Mock request"
        )
        session.state = state
        if state == .waitingForClarification {
            session.clarificationPrompt = "Which folder?"
        } else if state == .waitingForConfirmation {
            session.confirmationPrompt = "Should I delete?"
        } else if state == .waitingForPermission {
            session.permissionDescription = "Full Disk Access"
        }
        return TaskSnapshot(session: session)
    }
}
