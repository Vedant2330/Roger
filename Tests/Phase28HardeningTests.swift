import Foundation
import CoreGraphics
import RogerCore

@main
struct Phase28HardeningTests {
    static func main() async {
        print("=== Roger Phase 2.8 Visual Perception & Response Delivery Hardening Unit Tests ===")

        await testFullSemanticVisionResponsePreservation()
        await testSemanticVisualInspectionRemainsSeparateFromPhysicalAction()
        await testNaturalLanguageTargetResolution()
        await testSpatialTargetRanking()
        await testAmbiguousTargetSafety()
        await testSafetyInvariantNoBlindClicking()
        await testContextAwareTargetResolution()
        await testContextAwareNaturalLanguageVariant()
        await testContextAndSpatialResolution()
        await testContextDoesNotBecomeHardcodedApplicationLogic()
        await testAmbiguousSameContextTargets()
        await testContextNotFoundDoesNotFallbackBlindly()
        await testAXPressFailureNoUIStateChangeRejection()
        await testStaticOCRPreExistingTextRejection()
        await testAXPressFailureTriggersPhysicalMouseFallbackAndPasses()
        await testPhysicalFallbackUnverifiedRejection()
        await testNaturalLanguageSpatialPhrasesNormalization()
        await testTaskCompletionResponseOwnership()
        await testLongPTTUtteranceContinuityAndDeduplication()
        await testStaleGenerationProtection()

        print("\n=== ALL PHASE 2.8 HARDENING TESTS PASSED SUCCESSFULLY! ===")
    }

    // 1. Full Semantic Vision Response Preservation
    static func testFullSemanticVisionResponsePreservation() async {
        print("1. testFullSemanticVisionResponsePreservation...")

        let longSemanticSummary = """
        Done, sir. You currently have a macOS Finder window open to the 'Roger' project directory.
        Here is a summary of what's on your screen:
        Navigation Sidebar (Left): Standard Finder shortcuts including Favorites, Locations (Desktop, Documents, Downloads).
        Main File List (Center): Project subdirectories including Core, Hermes, Services, Tests, and UI.
        Status Bar (Bottom): Showing 15 items with 420 GB available.
        Background: Terminal window displaying active swift test output.
        """

        let response = ResponseComposer.compose(
            input: .taskCompleted(resultText: longSemanticSummary, snapshot: nil)
        )

        assert(!response.displayText.isEmpty, "displayText should not be empty")
        assert(!response.spokenText.isEmpty, "spokenText should not be empty")

        // Invariant: Full semantic summary must be preserved without 2-sentence truncation
        assert(response.spokenText.contains("Navigation Sidebar"), "spokenText must contain Navigation Sidebar")
        assert(response.spokenText.contains("Main File List"), "spokenText must contain Main File List")
        assert(response.spokenText.contains("Status Bar"), "spokenText must contain Status Bar")
        assert(response.spokenText.contains("Background"), "spokenText must contain Background")
        assert(response.displayText.contains("Background"), "displayText must contain Background")

        print("   [PASSED]")
    }

    // 2. Semantic Inspection Isolation Test
    @MainActor
    static func testSemanticVisualInspectionRemainsSeparateFromPhysicalAction() async {
        print("2. testSemanticVisualInspectionRemainsSeparateFromPhysicalAction...")

        let taskManager = TaskManager(hermesService: HermesService(transport: TestMockHermesTransport()))
        let mockVision = MockMultimodalVisionGateway { image, prompt, auxText, contexts in
            return "Screen displays Finder window and Terminal."
        }
        let mockExecutor = MockVisualActionExecutor()

        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: nil,
                proposedAction: .visualInspection(prompt: req.userInput)
            )
        }

        let controller = ConversationController(
            taskManager: taskManager,
            omniRouteGateway: mockGateway,
            visualActionExecutor: mockExecutor,
            multimodalVisionGateway: mockVision,
            screenCaptureHandler: { createTestCGImage() }
        )

        let result = await controller.handleUserInput("What's on my screen?", generationID: UUID())

        assert(mockVision.recordedPrompts.count == 1, "MultimodalVisionGateway should be called for visual query")
        assert(!mockExecutor.didExecuteVisualAction, "VisualActionExecutor should NEVER be called for visual query")
        assert(result.rogerResponse.displayText.contains("Finder window"), "Response text must come from MultimodalVisionGateway")

        print("   [PASSED]")
    }

    // 3. Natural Language Target Resolution
    static func testNaturalLanguageTargetResolution() async {
        print("3. testNaturalLanguageTargetResolution...")

        let engine = VisualPerceptionEngine()

        let createTarget = PerceivedUIElement(
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            accessibilityTargets: [createTarget],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        // Case A: "Create button on the right top"
        let reqA = VisualActionRequest.parse(from: "Create button on the right top")
        let resA = engine.resolveTarget(request: reqA, snapshot: snapshot)
        assert(resA.ambiguityState == .resolved, "Target should resolve for 'Create button on the right top'")
        assert(resA.target?.label == "Create", "Target label should be 'Create'")

        // Case B: "click the Create button on the top right"
        let reqB = VisualActionRequest.parse(from: "click the Create button on the top right")
        let resB = engine.resolveTarget(request: reqB, snapshot: snapshot)
        assert(resB.ambiguityState == .resolved, "Target should resolve for 'click the Create button on the top right'")
        assert(resB.target?.label == "Create", "Target label should be 'Create'")

        // Case C: "click Create"
        let reqC = VisualActionRequest.parse(from: "click Create")
        let resC = engine.resolveTarget(request: reqC, snapshot: snapshot)
        assert(resC.ambiguityState == .resolved, "Target should resolve for 'click Create'")
        assert(resC.target?.label == "Create", "Target label should be 'Create'")

        print("   [PASSED]")
    }

    // 4. Spatial Target Ranking
    static func testSpatialTargetRanking() async {
        print("4. testSpatialTargetRanking...")

        let engine = VisualPerceptionEngine()

        let topRightButton = PerceivedUIElement(
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let topLeftButton = PerceivedUIElement(
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 100, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 100, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            accessibilityTargets: [topRightButton, topLeftButton],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "click the Create button on the top right")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .resolved, "Spatial descriptor 'top right' should uniquely resolve top-right target")
        assert(res.target?.bounds.origin.x == 1700, "Should select top-right candidate at x=1700, not top-left candidate")

        print("   [PASSED]")
    }

    // 5. Ambiguous Target Safety
    static func testAmbiguousTargetSafety() async {
        print("5. testAmbiguousTargetSafety...")

        let engine = VisualPerceptionEngine()

        let buttonA = PerceivedUIElement(
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let buttonB = PerceivedUIElement(
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1750, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1750, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            accessibilityTargets: [buttonA, buttonB],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "click Create")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        if case .ambiguous(let matches) = res.ambiguityState {
            assert(matches.count == 2, "Ambiguity state should return both matches")
        } else {
            assertionFailure("Expected ambiguity state .ambiguous for identical duplicate targets")
        }

        print("   [PASSED]")
    }

    // 6. Safety Invariant: No Blind Clicking
    static func testSafetyInvariantNoBlindClicking() async {
        print("6. testSafetyInvariantNoBlindClicking...")

        let engine = VisualPerceptionEngine()

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            accessibilityTargets: [],
            recognizedText: [],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "click NonExistentWidget")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .notFound, "Non-existent target should be notFound")
        assert(res.target == nil, "Target should be nil")

        print("   [PASSED]")
    }

    // 7. Context-Aware Target Resolution
    static func testContextAwareTargetResolution() async {
        print("7. testContextAwareTargetResolution...")

        let engine = VisualPerceptionEngine()

        let youtubeWindow = WindowContext(windowID: 101, title: "YouTube - Google Chrome", bounds: CGRect(x: 1000, y: 0, width: 920, height: 1080), isMain: true)
        let finderWindow = WindowContext(windowID: 102, title: "Roger — Finder", bounds: CGRect(x: 0, y: 0, width: 900, height: 1080), isMain: false)

        let youtubeCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let finderCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 100, y: 200, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 100, y: 200, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            windows: [youtubeWindow, finderWindow],
            accessibilityTargets: [youtubeCreate, finderCreate],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "Click Create on YouTube")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .resolved, "Target should uniquely resolve YouTube candidate")
        assert(res.target?.id == youtubeCreate.id, "Target should be the YouTube Create button")

        print("   [PASSED]")
    }

    // 8. Context-Aware Natural Language Variant
    static func testContextAwareNaturalLanguageVariant() async {
        print("8. testContextAwareNaturalLanguageVariant...")

        let engine = VisualPerceptionEngine()

        let youtubeWindow = WindowContext(windowID: 101, title: "YouTube - Google Chrome", bounds: CGRect(x: 1000, y: 0, width: 920, height: 1080), isMain: true)
        let finderWindow = WindowContext(windowID: 102, title: "Roger — Finder", bounds: CGRect(x: 0, y: 0, width: 900, height: 1080), isMain: false)

        let youtubeCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let finderCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 100, y: 200, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 100, y: 200, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            windows: [youtubeWindow, finderWindow],
            accessibilityTargets: [youtubeCreate, finderCreate],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "Create button on my YouTube tab")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .resolved, "Target should resolve for 'Create button on my YouTube tab'")
        assert(res.target?.id == youtubeCreate.id, "Target should be the YouTube Create button")

        print("   [PASSED]")
    }

    // 9. Context and Spatial Resolution
    static func testContextAndSpatialResolution() async {
        print("9. testContextAndSpatialResolution...")

        let engine = VisualPerceptionEngine()

        let youtubeWindow = WindowContext(windowID: 101, title: "YouTube - Google Chrome", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080), isMain: true)

        let youtubeTopRightCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let youtubeBottomLeftCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 100, y: 900, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 100, y: 900, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            windows: [youtubeWindow],
            accessibilityTargets: [youtubeTopRightCreate, youtubeBottomLeftCreate],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "Click the Create button on the top right of YouTube")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .resolved, "Combined context + spatial query should resolve top-right YouTube candidate")
        assert(res.target?.id == youtubeTopRightCreate.id, "Target should be the top-right YouTube Create button")

        print("   [PASSED]")
    }

    // 10. Generic Application Context (Not Hardcoded to YouTube)
    static func testContextDoesNotBecomeHardcodedApplicationLogic() async {
        print("10. testContextDoesNotBecomeHardcodedApplicationLogic...")

        let engine = VisualPerceptionEngine()

        let vscodeWindow = WindowContext(windowID: 201, title: "VisualPerception.swift — VS Code", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080), isMain: true)

        let vscodeSave = PerceivedUIElement(
            id: UUID(),
            label: "Save",
            role: "AXButton",
            bounds: CGRect(x: 500, y: 400, width: 60, height: 25),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Save", bounds: CGRect(x: 500, y: 400, width: 60, height: 25), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            windows: [vscodeWindow],
            accessibilityTargets: [vscodeSave],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "Click Save in VS Code")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .resolved, "Generic application context 'VS Code' should resolve")
        assert(res.target?.id == vscodeSave.id, "Target should be VS Code Save button")

        print("   [PASSED]")
    }

    // 11. Ambiguous Same Context Targets
    static func testAmbiguousSameContextTargets() async {
        print("11. testAmbiguousSameContextTargets...")

        let engine = VisualPerceptionEngine()

        let youtubeWindow = WindowContext(windowID: 101, title: "YouTube - Google Chrome", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080), isMain: true)

        let youtubeCreate1 = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1700, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let youtubeCreate2 = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 1750, y: 50, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1750, y: 50, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            windows: [youtubeWindow],
            accessibilityTargets: [youtubeCreate1, youtubeCreate2],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "Click Create on YouTube")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        if case .ambiguous(let matches) = res.ambiguityState {
            assert(matches.count == 2, "Duplicate same-context targets must remain ambiguous")
        } else {
            assertionFailure("Expected .ambiguous for duplicate same-context targets")
        }

        print("   [PASSED]")
    }

    // 12. Context Not Found Does Not Fallback Blindly
    static func testContextNotFoundDoesNotFallbackBlindly() async {
        print("12. testContextNotFoundDoesNotFallbackBlindly...")

        let engine = VisualPerceptionEngine()

        let finderWindow = WindowContext(windowID: 102, title: "Roger — Finder", bounds: CGRect(x: 0, y: 0, width: 900, height: 1080), isMain: true)

        let finderCreate = PerceivedUIElement(
            id: UUID(),
            label: "Create",
            role: "AXButton",
            bounds: CGRect(x: 100, y: 200, width: 80, height: 30),
            confidence: 1.0,
            source: .accessibility,
            candidate: TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 100, y: 200, width: 80, height: 30), confidence: 1.0)
        )

        let snapshot = VisualPerceptionSnapshot(
            timestamp: Date(),
            windows: [finderWindow],
            accessibilityTargets: [finderCreate],
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        let req = VisualActionRequest.parse(from: "Click Create on YouTube")
        let res = engine.resolveTarget(request: req, snapshot: snapshot)

        assert(res.ambiguityState == .notFound, "Non-matching context request should return notFound")
        assert(res.target == nil, "Should NOT fall back to clicking random candidate in another context")

        print("   [PASSED]")
    }

    // 13. AXPress returns success but no UI state change -> NOT VERIFIED / NOT SUCCESS
    static func testAXPressFailureNoUIStateChangeRejection() async {
        print("13. testAXPressFailureNoUIStateChangeRejection...")

        let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)

        let targetCand = TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30))
        let req = VisualActionRequest.parse(from: "Click Create")
        let expectation = UIStateExpectation.infer(from: req, candidate: targetCand)

        let ocrItem = VisionRecognizedText(text: "Create", normalizedBounds: .zero, confidence: 0.95)
        let preSnapshot = VisualPerceptionSnapshot(
            accessibilityTargets: [PerceivedUIElement(label: "Create", role: "AXButton", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), candidate: targetCand)],
            recognizedText: [ocrItem]
        )

        // Post-snapshot identical to pre-snapshot (no new menu, no selection change)
        let postSnapshot = VisualPerceptionSnapshot(
            accessibilityTargets: [PerceivedUIElement(label: "Create", role: "AXButton", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), candidate: targetCand)],
            recognizedText: [ocrItem]
        )

        let result = await verifier.verifyAction(
            request: req,
            targetResolution: TargetResolution(target: PerceivedUIElement(label: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), candidate: targetCand), displayLabel: "Create", ambiguityState: .resolved),
            expectation: expectation,
            preSnapshot: preSnapshot,
            postSnapshot: postSnapshot
        )

        assert(result.status == VerificationStatus.unverified, "Static pre-existing OCR without UI mutation must return .unverified, NOT .passed")
        print("   [PASSED]")
    }

    // 14. Pre-OCR contains "Create", Post-OCR contains "Create" + "Upload video" -> PASSED
    static func testStaticOCRPreExistingTextRejection() async {
        print("14. testStaticOCRPreExistingTextRejection...")

        let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)

        let targetCand = TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30))
        let req = VisualActionRequest.parse(from: "Click Create")
        let expectation = UIStateExpectation.infer(from: req, candidate: targetCand)

        let preOCR = [VisionRecognizedText(text: "Create", normalizedBounds: .zero, confidence: 0.95)]
        let postOCR = [
            VisionRecognizedText(text: "Create", normalizedBounds: .zero, confidence: 0.95),
            VisionRecognizedText(text: "Upload video", normalizedBounds: .zero, confidence: 0.90)
        ]

        let preSnapshot = VisualPerceptionSnapshot(recognizedText: preOCR)
        let postSnapshot = VisualPerceptionSnapshot(recognizedText: postOCR)

        let result = await verifier.verifyAction(
            request: req,
            targetResolution: TargetResolution(target: PerceivedUIElement(label: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), candidate: targetCand), displayLabel: "Create", ambiguityState: .resolved),
            expectation: expectation,
            preSnapshot: preSnapshot,
            postSnapshot: postSnapshot
        )

        assert(result.status == VerificationStatus.passed, "Newly appeared destination OCR text 'Upload video' must verify success")
        assert(result.detail.contains("Upload video"), "Detail must specify newly appeared text")
        print("   [PASSED]")
    }

    // 15. AXPress returns success but fails verification -> Fallback physical cursor click executes and passes
    static func testAXPressFailureTriggersPhysicalMouseFallbackAndPasses() async {
        print("15. testAXPressFailureTriggersPhysicalMouseFallbackAndPasses...")

        let mockAX = MockAXProviderForFallback(axPressResult: true)
        let mockCursor = MockCursorControllerForFallback()
        let mockVerifier = MockVerifierForFallback(passOnCursorClick: true)
        let mockPerception = MockPerceptionForFallback()

        let executor = VisualActionExecutor(
            accessibilityProvider: mockAX,
            verifier: mockVerifier,
            cursorController: mockCursor,
            perceptionEngine: mockPerception
        )

        let req = VisualActionRequest.parse(from: "Click Create")
        let result = await executor.execute(request: req)

        assert(result.status == VisualExecutionStatus.success, "Action should succeed via cursor click fallback")
        assert(mockCursor.didClick, "Physical cursor click MUST be invoked as fallback when AXPress fails verification")
        assert(result.message.contains("Clicked"), "Verified action should produce success message")

        print("   [PASSED]")
    }

    // 16. AXPress returns success, fallback click occurs, but UI remains unchanged -> FAILURE / UNVERIFIED (Never "Clicked")
    static func testPhysicalFallbackUnverifiedRejection() async {
        print("16. testPhysicalFallbackUnverifiedRejection...")

        let mockAX = MockAXProviderForFallback(axPressResult: true)
        let mockCursor = MockCursorControllerForFallback()
        let mockVerifier = MockVerifierForFallback(passOnCursorClick: false) // Always fails verification
        let mockPerception = MockPerceptionForFallback()

        let executor = VisualActionExecutor(
            accessibilityProvider: mockAX,
            verifier: mockVerifier,
            cursorController: mockCursor,
            perceptionEngine: mockPerception
        )

        let req = VisualActionRequest.parse(from: "Click Create")
        let result = await executor.execute(request: req)

        assert(result.status == VisualExecutionStatus.failure || result.verificationStatus != VerificationStatus.passed, "Unverified action must fail")
        assert(!result.message.contains("Clicked '"), "Unverified action MUST NOT report 'Clicked'")

        print("   [PASSED]")
    }

    // 17. Natural language spatial and filler phrases normalization
    static func testNaturalLanguageSpatialPhrasesNormalization() async {
        print("17. testNaturalLanguageSpatialPhrasesNormalization...")

        // A. "Create button which is on the right"
        let qA = TargetSearchQuery.parse(from: "Create button which is on the right")
        assert(qA.cleanLabel == "create", "cleanLabel should be 'create'")
        assert(qA.spatialRegion == .right, "spatialRegion should be .right")

        // B. "Create button which is up there in the right side"
        let qB = TargetSearchQuery.parse(from: "Create button which is up there in the right side")
        assert(qB.cleanLabel == "create", "cleanLabel should be 'create'")
        assert(qB.spatialRegion == .topRight || qB.spatialRegion == .right, "spatialRegion should be .topRight or .right")

        // C. "Create button on the right upside"
        let qC = TargetSearchQuery.parse(from: "Create button on the right upside")
        assert(qC.cleanLabel == "create", "cleanLabel should be 'create'")
        assert(qC.spatialRegion == .topRight, "spatialRegion should be .topRight")

        // D. "Create button on my YouTube page"
        let qD = TargetSearchQuery.parse(from: "Create button on my YouTube page")
        assert(qD.cleanLabel == "create", "cleanLabel should be 'create'")
        assert(qD.contextualTerm?.lowercased() == "youtube", "contextualTerm should be 'YouTube'")

        print("   [PASSED]")
    }

    // 18. Task completion result reaches final spoken response ownership
    @MainActor
    static func testTaskCompletionResponseOwnership() async {
        print("18. testTaskCompletionResponseOwnership...")

        let coordinator = ResponseCoordinator()
        let genID = UUID()
        let taskID = UUID()

        let context = coordinator.startTurn(generationID: genID)

        // 1. Initial conversational turn start claim
        let initialClaim = coordinator.claimAndAcceptTurnResponse(context: context, taskID: taskID)
        assert(initialClaim, "Initial task start response should be accepted")

        // 2. Task event completed for active taskID should be accepted for final response
        let completionEvent = TaskEvent.completed(taskID: taskID, resultText: "I created the folder Direct Test.")
        let taskCompletionClaim = coordinator.evaluateTaskEventResponse(event: completionEvent, taskID: taskID)

        assert(taskCompletionClaim, "Final TaskEvent.completed MUST be accepted as owned final response")

        // 3. Duplicate task event should be rejected
        let duplicateClaim = coordinator.evaluateTaskEventResponse(event: completionEvent, taskID: taskID)
        assert(!duplicateClaim, "Duplicate TaskEvent.completed MUST be rejected")

        print("   [PASSED]")
    }

    // 19. Long PTT utterance continuity and word-level deduplication
    @MainActor
    static func testLongPTTUtteranceContinuityAndDeduplication() async {
        print("19. testLongPTTUtteranceContinuityAndDeduplication...")

        let acc = "Tell me about the pictures seen on my"
        let partWithOverlap = "seen on my and tell me where it was taken"

        let combinedOverlap = VoiceInteractionController.combineTranscripts(accumulated: acc, partial: partWithOverlap)
        assert(combinedOverlap == "Tell me about the pictures seen on my and tell me where it was taken", "Overlapping words 'seen on my' must be deduplicated cleanly")

        let partNoOverlap = "and tell me where it was taken"
        let combinedNoOverlap = VoiceInteractionController.combineTranscripts(accumulated: acc, partial: partNoOverlap)
        assert(combinedNoOverlap == "Tell me about the pictures seen on my and tell me where it was taken", "Non-overlapping segments combine with space")

        let identicalPart = "Tell me about the pictures seen on my"
        let combinedIdentical = VoiceInteractionController.combineTranscripts(accumulated: acc, partial: identicalPart)
        assert(combinedIdentical == acc, "Identical transcript must return accumulated text")

        print("   [PASSED]")
    }

    // 20. Stale generation protection suppresses stale presentation
    @MainActor
    static func testStaleGenerationProtection() async {
        print("20. testStaleGenerationProtection...")

        let coordinator = ResponseCoordinator()

        let genID1 = UUID()
        let context1 = coordinator.startTurn(generationID: genID1)

        let genID2 = UUID()
        let context2 = coordinator.startTurn(generationID: genID2)

        // Old turn context1 should be cancelled
        assert(context1.isCancelled, "Old turn context must be marked cancelled when new turn starts")

        let claimOld = coordinator.claimAndAcceptTurnResponse(context: context1, taskID: nil)
        assert(!claimOld, "Response for cancelled old turn context MUST be rejected")

        let claimNew = coordinator.claimAndAcceptTurnResponse(context: context2, taskID: nil)
        assert(claimNew, "Response for active turn context MUST be accepted")

        print("   [PASSED]")
    }

    private static func createTestCGImage() -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil,
            width: 100,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 400,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return context.makeImage()!
    }
}

// MARK: - Mocks for Testing

private final class MockAXProviderForFallback: AccessibilityProviderProtocol, @unchecked Sendable {
    let axPressResult: Bool
    init(axPressResult: Bool) { self.axPressResult = axPressResult }
    func isPermissionGranted() -> Bool { true }
    func findTargets(label: String, role: String?, appBundleID: String?, maxDepth: Int?) async -> [TargetCandidate] {
        [TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30))]
    }
    func performPress(candidate: TargetCandidate) async -> Bool { axPressResult }
}

private final class MockCursorControllerForFallback: CursorControllerProtocol, @unchecked Sendable {
    var didClick = false
    func movePointer(to point: CGPoint) async -> Bool { true }
    func click(at point: CGPoint) async -> Bool { didClick = true; return true }
    func doubleClick(at point: CGPoint) async -> Bool { true }
    func rightClick(at point: CGPoint) async -> Bool { true }
    func move(to point: CGPoint) async -> Bool { true }
    func drag(from start: CGPoint, to end: CGPoint) async -> Bool { true }
}

private final class MockVerifierForFallback: VisualVerifierProtocol, @unchecked Sendable {
    let passOnCursorClick: Bool
    private var callCount = 0

    init(passOnCursorClick: Bool) { self.passOnCursorClick = passOnCursorClick }

    func verifyAction(request: VisualActionRequest, candidate: TargetCandidate?, mechanism: InteractionMechanism, expectation: UIStateExpectation, preActionOCR: [VisionRecognizedText]?) async -> VerificationResult {
        callCount += 1
        if callCount == 1 {
            return VerificationResult(status: .unverified, detail: "AXPress failed verification")
        } else {
            return passOnCursorClick ? VerificationResult(status: .passed, detail: "Fallback cursor click verified") : VerificationResult(status: .unverified, detail: "Fallback cursor click unverified")
        }
    }

    func verifyAction(request: VisualActionRequest, targetResolution: TargetResolution?, expectation: UIStateExpectation, preSnapshot: VisualPerceptionSnapshot?, postSnapshot: VisualPerceptionSnapshot?) async -> VerificationResult {
        await verifyAction(request: request, candidate: targetResolution?.target?.candidate, mechanism: targetResolution?.availableMechanisms.first ?? .accessibility, expectation: expectation, preActionOCR: preSnapshot?.recognizedText)
    }
}

private final class MockPerceptionForFallback: VisualPerceptionProtocol, @unchecked Sendable {
    func perceive(targetLabel: String?, appBundleID: String?) async throws -> VisualPerceptionSnapshot {
        let cand = TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30))
        return VisualPerceptionSnapshot(accessibilityTargets: [PerceivedUIElement(label: "Create", role: "AXButton", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), candidate: cand)])
    }
    func resolveTarget(request: VisualActionRequest, snapshot: VisualPerceptionSnapshot) -> TargetResolution {
        let cand = TargetCandidate(role: "AXButton", title: "Create", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30))
        return TargetResolution(target: PerceivedUIElement(label: "Create", role: "AXButton", bounds: CGRect(x: 1700, y: 50, width: 80, height: 30), candidate: cand), displayLabel: "Create", ambiguityState: .resolved)
    }
}

private final class TestMockHermesTransport: HermesTransport, @unchecked Sendable {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse {
        HermesResponse(text: "Done", sessionId: sessionId ?? "sess_1", exitCode: 0, error: nil)
    }
    func streamRequest(_ query: String, sessionId: String?, taskID: UUID?) -> AsyncStream<HermesTransportEvent> {
        AsyncStream { continuation in
            continuation.yield(.completed(response: HermesResponse(text: "Done", sessionId: sessionId ?? "sess_1", exitCode: 0, error: nil)))
            continuation.finish()
        }
    }
    func cancelCurrentRequest() async {}
    func checkAvailability() async -> Bool { true }
}

private final class MockVisualActionExecutor: VisualActionExecutorProtocol, @unchecked Sendable {
    var didExecuteVisualAction = false
    func execute(request: VisualActionRequest) async -> VisualActionResult {
        didExecuteVisualAction = true
        return VisualActionResult(
            status: .success,
            verificationStatus: .passed,
            message: "Action executed",
            actionType: .click
        )
    }
}
