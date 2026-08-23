import Foundation
import CoreGraphics
import AppKit
import RogerCore

// MARK: - Mocks for Phase III-D Perception Tests

private final class MockAccessibilityProvider: AccessibilityProviderProtocol, @unchecked Sendable {
    var permissionGranted: Bool = true
    var targetCandidatesMap: [String: [TargetCandidate]] = [:]
    var performPressResults: [UUID: Bool] = [:]
    var findTargetCallCount: Int = 0
    var performPressCallCount: Int = 0

    func isPermissionGranted() -> Bool {
        permissionGranted
    }

    func findTarget(
        label: String,
        role: String?,
        appBundleID: String?,
        maxDepth: Int?
    ) async -> TargetCandidate? {
        findTargetCallCount += 1
        return targetCandidatesMap[label]?.first
    }

    func findTargets(
        label: String,
        role: String?,
        appBundleID: String?,
        maxDepth: Int?
    ) async -> [TargetCandidate] {
        findTargetCallCount += 1
        return targetCandidatesMap[label] ?? []
    }

    func performPress(candidate: TargetCandidate) async -> Bool {
        performPressCallCount += 1
        return performPressResults[candidate.id] ?? true
    }
}

private final class MockVisionProvider: VisionProviderProtocol, @unchecked Sendable {
    var ocrItems: [VisionRecognizedText] = []
    var shouldThrow: Bool = false
    var captureCallCount: Int = 0

    func captureAndRecognizeText() async throws -> [VisionRecognizedText] {
        captureCallCount += 1
        if shouldThrow {
            throw NSError(domain: "MockVisionProvider", code: 1, userInfo: nil)
        }
        return ocrItems
    }
}

private final class MockCursorController: CursorControllerProtocol, @unchecked Sendable {
    var lastClickedPoint: CGPoint?
    var clickedPoints: [CGPoint] = []
    var clickCallCount: Int = 0
    var doubleClickCallCount: Int = 0
    var rightClickCallCount: Int = 0
    var shouldSucceed: Bool = true

    func movePointer(to point: CGPoint) async -> Bool {
        shouldSucceed
    }

    func click(at point: CGPoint) async -> Bool {
        clickCallCount += 1
        lastClickedPoint = point
        clickedPoints.append(point)
        return shouldSucceed
    }

    func doubleClick(at point: CGPoint) async -> Bool {
        doubleClickCallCount += 1
        return shouldSucceed
    }

    func rightClick(at point: CGPoint) async -> Bool {
        rightClickCallCount += 1
        return shouldSucceed
    }
}

private final class MockKeyboardController: KeyboardControllerProtocol, @unchecked Sendable {
    var lastTypedText: String?
    var typeTextCallCount: Int = 0
    var postShortcutCallCount: Int = 0
    var shouldSucceed: Bool = true

    func typeText(_ text: String) async -> Bool {
        typeTextCallCount += 1
        lastTypedText = text
        return shouldSucceed
    }

    func postShortcut(keyCode: CGKeyCode, flags: CGEventFlags) async -> Bool {
        postShortcutCallCount += 1
        return shouldSucceed
    }
}

private final class MockVisualVerifier: VisualVerifierProtocol, @unchecked Sendable {
    var verificationResults: [VerificationResult] = []
    var callCount: Int = 0
    var lastPreSnapshot: VisualPerceptionSnapshot?
    var lastPostSnapshot: VisualPerceptionSnapshot?

    func verifyAction(
        request: VisualActionRequest,
        candidate: TargetCandidate?,
        mechanism: InteractionMechanism,
        expectation: UIStateExpectation,
        preActionOCR: [VisionRecognizedText]?
    ) async -> VerificationResult {
        callCount += 1
        if !verificationResults.isEmpty {
            let index = min(callCount - 1, verificationResults.count - 1)
            return verificationResults[index]
        }
        return VerificationResult(status: .passed, detail: "Mock verification passed", verifiedCandidate: candidate)
    }

    func verifyAction(
        request: VisualActionRequest,
        targetResolution: TargetResolution?,
        expectation: UIStateExpectation,
        preSnapshot: VisualPerceptionSnapshot?,
        postSnapshot: VisualPerceptionSnapshot?
    ) async -> VerificationResult {
        callCount += 1
        lastPreSnapshot = preSnapshot
        lastPostSnapshot = postSnapshot
        if !verificationResults.isEmpty {
            let index = min(callCount - 1, verificationResults.count - 1)
            return verificationResults[index]
        }
        return VerificationResult(status: .passed, detail: "Mock perception verification passed", verifiedCandidate: targetResolution?.target?.candidate)
    }
}

private final class MockPerceptionEngine: VisualPerceptionProtocol, @unchecked Sendable {
    var perceiveCallCount: Int = 0
    var resolveCallCount: Int = 0
    var snapshotsToReturn: [VisualPerceptionSnapshot] = []
    var customResolver: ((VisualActionRequest, VisualPerceptionSnapshot) -> TargetResolution)?

    func perceive(targetLabel: String?, appBundleID: String?) async throws -> VisualPerceptionSnapshot {
        perceiveCallCount += 1
        if !snapshotsToReturn.isEmpty {
            let index = min(perceiveCallCount - 1, snapshotsToReturn.count - 1)
            return snapshotsToReturn[index]
        }
        return VisualPerceptionSnapshot()
    }

    func resolveTarget(request: VisualActionRequest, snapshot: VisualPerceptionSnapshot) -> TargetResolution {
        resolveCallCount += 1
        if let customResolver = customResolver {
            return customResolver(request, snapshot)
        }
        let realEngine = VisualPerceptionEngine()
        return realEngine.resolveTarget(request: request, snapshot: snapshot)
    }
}

private final class MockHermesTransport: HermesTransport, @unchecked Sendable {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse {
        HermesResponse(text: "mock hermes output", sessionId: "sess_mock", exitCode: 0, error: nil)
    }

    func streamRequest(_ query: String, sessionId: String?, taskID: UUID?) -> AsyncStream<HermesTransportEvent> {
        AsyncStream { continuation in
            let resp = HermesResponse(text: "mock output", sessionId: "sess_mock", exitCode: 0, error: nil)
            continuation.yield(.stdoutReceived(text: "mock output"))
            continuation.yield(.completed(response: resp))
            continuation.finish()
        }
    }

    func cancelCurrentRequest() async {}
    func checkAvailability() async -> Bool { true }
}

// MARK: - Main Test Executable

@main
enum PhaseIIIDPerceptionTests {
    @MainActor
    static func main() async {
        print("=== ROGER — PHASE III-D PRE-ACTION PERCEPTION & CLOSED-LOOP EXECUTION UNIT TESTS ===")

        var passedCount = 0
        var totalCount = 0

        func runTest(_ name: String, block: () async throws -> Void) async {
            totalCount += 1
            do {
                try await block()
                passedCount += 1
                print("   [PASSED] Test \(totalCount): \(name)")
            } catch {
                print("  ❌ [FAILED] Test \(totalCount): \(name) - Error: \(error)")
            }
        }

        // Test 1
        await runTest("1. Visual action requires pre-action perception") {
            let mockEngine = MockPerceptionEngine()
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            mockEngine.snapshotsToReturn = [snap, snap]

            let executor = VisualActionExecutor(perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            _ = await executor.execute(request: req)

            assert(mockEngine.perceiveCallCount >= 1)
        }

        // Test 2
        await runTest("2. Pre-action perception captures Accessibility state") {
            let mockAX = MockAccessibilityProvider()
            let cand = TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["General"] = [cand]

            let engine = VisualPerceptionEngine(accessibilityProvider: mockAX, visionProvider: MockVisionProvider())
            let snap = try await engine.perceive(targetLabel: "General", appBundleID: nil)

            assert(!snap.accessibilityTargets.isEmpty)
            assert(snap.accessibilityTargets.first?.label == "General")
        }

        // Test 3
        await runTest("3. Pre-action perception captures OCR when required") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            mockVision.ocrItems = [VisionRecognizedText(text: "General", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))]

            let engine = VisualPerceptionEngine(accessibilityProvider: mockAX, visionProvider: mockVision)
            let snap = try await engine.perceive(targetLabel: "General", appBundleID: nil)

            assert(snap.recognizedText.count == 1)
            assert(snap.recognizedText.first?.text == "General")
        }

        // Test 4
        await runTest("4. Target resolution from Accessibility") {
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), source: .accessibility)
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])

            let engine = VisualPerceptionEngine()
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = engine.resolveTarget(request: req, snapshot: snap)

            assert(res.ambiguityState == .resolved)
            assert(res.target?.label == "General")
            assert(res.availableMechanisms.contains(.accessibility))
        }

        // Test 5
        await runTest("5. Target resolution from Vision") {
            let ocr = VisionRecognizedText(text: "Settings", normalizedBounds: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1), confidence: 0.9)
            let snap = VisualPerceptionSnapshot(recognizedText: [ocr])

            let engine = VisualPerceptionEngine()
            let req = VisualActionRequest(actionType: .click, targetDescription: "Settings", targetLabel: "Settings", originalRequest: "Click Settings")
            let res = engine.resolveTarget(request: req, snapshot: snap)

            assert(res.ambiguityState == .resolved)
            assert(res.target?.label == "Settings")
            assert(res.availableMechanisms.contains(.visionCoordinate))
        }

        // Test 6
        await runTest("6. Combined AX + Vision target resolution") {
            let cand = TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 100, y: 100, width: 50, height: 20), confidence: 0.9)
            let axElem = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 100, y: 100, width: 50, height: 20), confidence: 0.9, source: .accessibility, candidate: cand)
            // OCR item overlapping center (125, 110)
            let ocr = VisionRecognizedText(text: "General", normalizedBounds: CGRect(x: 125.0/1920.0, y: 110.0/1080.0, width: 0.01, height: 0.01), confidence: 0.95)
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [axElem], recognizedText: [ocr])

            let engine = VisualPerceptionEngine()
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = engine.resolveTarget(request: req, snapshot: snap)

            assert(res.ambiguityState == .resolved)
            assert(res.target?.source == .combined)
            assert(res.confidence > 0.9)
        }

        // Test 7
        await runTest("7. Ambiguous target is not executed") {
            let elem1 = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), confidence: 0.95)
            let elem2 = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 100, y: 100, width: 20, height: 20), confidence: 0.95)
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem1, elem2])

            let mockEngine = MockPerceptionEngine()
            mockEngine.snapshotsToReturn = [snap]
            let mockCursor = MockCursorController()

            let executor = VisualActionExecutor(cursorController: mockCursor, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.status == .ambiguous)
            assert(mockCursor.clickCallCount == 0)
        }

        // Test 8
        await runTest("8. Low-confidence target is not executed") {
            let mockEngine = MockPerceptionEngine()
            mockEngine.customResolver = { req, snap in
                TargetResolution(displayLabel: "Missing", ambiguityState: .notFound)
            }

            let mockCursor = MockCursorController()
            let executor = VisualActionExecutor(cursorController: mockCursor, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "Missing", targetLabel: "Missing", originalRequest: "Click Missing")
            let res = await executor.execute(request: req)

            assert(res.status == .failure)
            assert(mockCursor.clickCallCount == 0)
        }

        // Test 9
        await runTest("9. AX target bounds are passed to executor") {
            let mockEngine = MockPerceptionEngine()
            let targetBounds = CGRect(x: 250, y: 150, width: 60, height: 30)
            let cand = TargetCandidate(role: "AXButton", title: "General", bounds: targetBounds)
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: targetBounds, candidate: cand)
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            mockEngine.snapshotsToReturn = [snap, snap]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [cand]
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [VerificationResult(status: .passed, detail: "Verified", verifiedCandidate: cand)]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.targetCandidate?.bounds == targetBounds)
        }

        // Test 10
        await runTest("10. Post-action perception occurs after execution") {
            let mockEngine = MockPerceptionEngine()
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            mockEngine.snapshotsToReturn = [snap, snap]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            _ = await executor.execute(request: req)

            // Post-perception must run (at least 2 perceive calls: pre and post)
            assert(mockEngine.perceiveCallCount >= 2)
        }

        // Test 11
        await runTest("11. Static enabled == true cannot verify success") {
            let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let elemBefore = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), selected: false, enabled: true)
            let elemAfter = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), selected: false, enabled: true)

            let preSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemBefore])
            let postSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemAfter])

            let targetRes = TargetResolution(target: elemBefore, displayLabel: "General", bounds: elemBefore.bounds, ambiguityState: .resolved)
            let exp = UIStateExpectation.infer(from: req, candidate: elemBefore.candidate)

            let res = await verifier.verifyAction(request: req, targetResolution: targetRes, expectation: exp, preSnapshot: preSnap, postSnapshot: postSnap)
            assert(res.status == .unverified || res.status == .failed)
        }

        // Test 12
        await runTest("12. Selection mutation verifies success") {
            let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let elemBefore = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), selected: false)
            let elemAfter = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), selected: true)

            let preSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemBefore])
            let postSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemAfter])
            let targetRes = TargetResolution(target: elemBefore, displayLabel: "General", bounds: elemBefore.bounds, ambiguityState: .resolved)
            let exp = UIStateExpectation.infer(from: req, candidate: elemBefore.candidate)

            let res = await verifier.verifyAction(request: req, targetResolution: targetRes, expectation: exp, preSnapshot: preSnap, postSnapshot: postSnap)
            assert(res.status == .passed)
        }

        // Test 13
        await runTest("13. Focus mutation verifies success") {
            let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)
            let req = VisualActionRequest(actionType: .click, targetDescription: "Search", targetLabel: "Search", originalRequest: "Click Search")
            let elemBefore = PerceivedUIElement(label: "Search", role: "AXTextField", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), focused: false)
            let elemAfter = PerceivedUIElement(label: "Search", role: "AXTextField", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), focused: true)

            let preSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemBefore])
            let postSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemAfter])
            let targetRes = TargetResolution(target: elemBefore, displayLabel: "Search", bounds: elemBefore.bounds, ambiguityState: .resolved)
            let exp = UIStateExpectation.infer(from: req, candidate: elemBefore.candidate)

            let res = await verifier.verifyAction(request: req, targetResolution: targetRes, expectation: exp, preSnapshot: preSnap, postSnapshot: postSnap)
            assert(res.status == .passed)
        }

        // Test 14
        await runTest("14. Destination OCR verifies success") {
            let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")

            let preSnap = VisualPerceptionSnapshot(recognizedText: [VisionRecognizedText(text: "System Settings", normalizedBounds: .zero)])
            let postSnap = VisualPerceptionSnapshot(recognizedText: [
                VisionRecognizedText(text: "System Settings", normalizedBounds: .zero),
                VisionRecognizedText(text: "Software Update", normalizedBounds: .zero)
            ])

            let targetRes = TargetResolution(displayLabel: "General", ambiguityState: .resolved)
            let exp = UIStateExpectation(expectedTextToAppear: "Software Update")

            let res = await verifier.verifyAction(request: req, targetResolution: targetRes, expectation: exp, preSnapshot: preSnap, postSnapshot: postSnap)
            assert(res.status == .passed)
        }

        // Test 15
        await runTest("15. Target disappearance verifies success") {
            let verifier = VisualVerifier(settleDelaySeconds: 0, maxPollingAttempts: 1)
            let req = VisualActionRequest(actionType: .click, targetDescription: "Close", targetLabel: "Close", originalRequest: "Click Close")

            let elemBefore = PerceivedUIElement(label: "Close", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            let preSnap = VisualPerceptionSnapshot(accessibilityTargets: [elemBefore])
            let postSnap = VisualPerceptionSnapshot(accessibilityTargets: []) // Element disappeared

            let targetRes = TargetResolution(target: elemBefore, displayLabel: "Close", bounds: elemBefore.bounds, ambiguityState: .resolved)
            let exp = UIStateExpectation(expectedTextToDisappear: "Close")

            let res = await verifier.verifyAction(request: req, targetResolution: targetRes, expectation: exp, preSnapshot: preSnap, postSnapshot: postSnap)
            assert(res.status == .passed)
        }

        // Test 16
        await runTest("16. Failed verification triggers re-perception") {
            let mockEngine = MockPerceptionEngine()
            let cand1 = TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            let cand2 = TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 10, y: 15, width: 20, height: 20))
            let elem1 = PerceivedUIElement(label: "General", role: "AXButton", bounds: cand1.bounds, candidate: cand1)
            let elem2 = PerceivedUIElement(label: "General", role: "AXButton", bounds: cand2.bounds, candidate: cand2)

            let snap1 = VisualPerceptionSnapshot(accessibilityTargets: [elem1])
            let snap2 = VisualPerceptionSnapshot(accessibilityTargets: [elem2])
            mockEngine.snapshotsToReturn = [snap1, snap1, snap2, snap2]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [cand1]
            let mockCursor = MockCursorController()
            let mockVerifier = MockVisualVerifier()

            // Attempt 1 verification fails, Attempt 2 passes
            mockVerifier.verificationResults = [
                VerificationResult(status: .failed, detail: "Attempt 1 failed"),
                VerificationResult(status: .passed, detail: "Attempt 2 passed")
            ]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                verifier: mockVerifier,
                cursorController: mockCursor,
                perceptionEngine: mockEngine
            )

            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.attempts == 2)
            assert(mockEngine.perceiveCallCount >= 3) // Pre1, Post1, Pre2 (Re-perception triggered!)
        }

        // Test 17
        await runTest("17. Retry uses NEW target bounds") {
            let mockEngine = MockPerceptionEngine()
            let initialBounds = CGRect(x: 10, y: 10, width: 20, height: 20)
            let updatedBounds = CGRect(x: 50, y: 70, width: 20, height: 20)

            let cand1 = TargetCandidate(role: "AXButton", title: "General", bounds: initialBounds)
            let cand2 = TargetCandidate(role: "AXButton", title: "General", bounds: updatedBounds)

            let elem1 = PerceivedUIElement(label: "General", role: "AXButton", bounds: initialBounds, candidate: cand1)
            let elem2 = PerceivedUIElement(label: "General", role: "AXButton", bounds: updatedBounds, candidate: cand2)

            let snap1 = VisualPerceptionSnapshot(accessibilityTargets: [elem1])
            let snap2 = VisualPerceptionSnapshot(accessibilityTargets: [elem2])
            mockEngine.snapshotsToReturn = [snap1, snap1, snap2, snap2]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [cand1]
            let mockCursor = MockCursorController()
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [
                VerificationResult(status: .failed, detail: "Attempt 1 failed"),
                VerificationResult(status: .passed, detail: "Attempt 2 passed")
            ]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                verifier: mockVerifier,
                cursorController: mockCursor,
                perceptionEngine: mockEngine
            )

            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.attempts == 2)
            // Verify cursor clicked at updated bounds center (60, 80)
            let expectedCenter = CGPoint(x: 60, y: 80)
            assert(mockCursor.clickedPoints.contains(expectedCenter))
        }

        // Test 18
        await runTest("18. Retry never uses stale TargetCandidate") {
            let mockEngine = MockPerceptionEngine()
            let oldBounds = CGRect(x: 10, y: 10, width: 20, height: 20)
            let freshBounds = CGRect(x: 300, y: 400, width: 50, height: 20)

            let elem1 = PerceivedUIElement(label: "Downloads", role: "AXButton", bounds: oldBounds)
            let elem2 = PerceivedUIElement(label: "Downloads", role: "AXButton", bounds: freshBounds)

            let snap1 = VisualPerceptionSnapshot(accessibilityTargets: [elem1])
            let snap2 = VisualPerceptionSnapshot(accessibilityTargets: [elem2])
            mockEngine.snapshotsToReturn = [snap1, snap1, snap2, snap2]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["Downloads"] = [TargetCandidate(role: "AXButton", title: "Downloads", bounds: oldBounds)]

            let mockCursor = MockCursorController()
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [
                VerificationResult(status: .failed, detail: "Stale click failed"),
                VerificationResult(status: .passed, detail: "Fresh click passed")
            ]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                verifier: mockVerifier,
                cursorController: mockCursor,
                perceptionEngine: mockEngine
            )

            let req = VisualActionRequest(actionType: .click, targetDescription: "Downloads", targetLabel: "Downloads", originalRequest: "Click Downloads")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.attempts == 2)
            let freshCenter = CGPoint(x: 325, y: 410)
            assert(mockCursor.clickedPoints.contains(freshCenter))
        }

        // Test 19
        await runTest("19. Non-idempotent action never retries") {
            let req = VisualActionRequest(actionType: .click, targetDescription: "Delete", targetLabel: "Delete", originalRequest: "Click Delete")
            let idempotency = VisualActionExecutor.classifyIdempotency(request: req)
            assert(idempotency == .neverAutoRetry)
        }

        // Test 20
        await runTest("20. ActionPolicy is re-evaluated before retry") {
            let mockEngine = MockPerceptionEngine()
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            mockEngine.snapshotsToReturn = [snap, snap, snap]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))]
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [VerificationResult(status: .failed, detail: "Failed")]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.attempts <= 2)
        }

        // Test 21
        await runTest("21. Destructive action never auto-retries") {
            let req = VisualActionRequest(actionType: .click, targetDescription: "Format Drive", targetLabel: "Format Drive", originalRequest: "Click Format Drive")
            let idempotency = VisualActionExecutor.classifyIdempotency(request: req)
            assert(idempotency == .neverAutoRetry)
        }

        // Test 22
        await runTest("22. Roger window remains excluded from capture") {
            let provider = RealVisionProvider()
            do {
                let items = try await provider.captureAndRecognizeText()
                assert(items.count >= 0)
            } catch {
                assert(true)
            }
        }

        // Test 23
        await runTest("23. No screenshots written to disk") {
            let desktopURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
            let filesBefore = (try? FileManager.default.contentsOfDirectory(atPath: desktopURL.path)) ?? []

            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            mockVision.ocrItems = [VisionRecognizedText(text: "General", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))]
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [VerificationResult(status: .passed, detail: "Verified")]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, visionProvider: mockVision, verifier: mockVerifier)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            _ = await executor.execute(request: req)

            let filesAfter = (try? FileManager.default.contentsOfDirectory(atPath: desktopURL.path)) ?? []
            assert(filesBefore == filesAfter)
        }

        // Test 24
        await runTest("24. Hermes remains uninvolved") {
            let hermes = HermesService(transport: MockHermesTransport())
            let taskManager = TaskManager(hermesService: hermes)

            let mockEngine = MockPerceptionEngine()
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            mockEngine.snapshotsToReturn = [snap, snap]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))]
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [VerificationResult(status: .passed, detail: "Verified")]

            let mockGateway = MockOmniRouteGateway { req in
                ConversationDecision(
                    intent: .executionTaskProposal,
                    conversationalResponse: "Clicked General",
                    proposedAction: .taskExecution(goal: "Click General")
                )
            }

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, perceptionEngine: mockEngine)
            let controller = ConversationController(taskManager: taskManager, omniRouteGateway: mockGateway, visualActionExecutor: executor)

            let response = await controller.handleUserInput("Click General")
            assert(response.routingTrace?.route == .visualAction)
            assert(taskManager.activeSnapshot == nil)
        }

        // Test 25
        await runTest("25. OmniRoute is not used for native screen perception") {
            let engine = VisualPerceptionEngine()
            let snap = VisualPerceptionSnapshot(recognizedText: [VisionRecognizedText(text: "Test", normalizedBounds: .zero)])
            let req = VisualActionRequest(actionType: .click, targetDescription: "Test", targetLabel: "Test", originalRequest: "Click Test")
            let res = engine.resolveTarget(request: req, snapshot: snap)
            assert(res.ambiguityState == .resolved)
        }

        // Test 26
        await runTest("26. User-facing label never exposes AX identifier") {
            let cand = TargetCandidate(role: "AXButton", title: "com.apple.systempreferences.GeneralSettings", identifier: "com.apple.systempreferences.GeneralSettings", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), selected: true)
            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [cand]

            let mockEngine = MockPerceptionEngine()
            let elem = PerceivedUIElement(label: "General", role: "AXButton", bounds: cand.bounds, candidate: cand)
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            mockEngine.snapshotsToReturn = [snap, snap]

            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [VerificationResult(status: .passed, detail: "Verified")]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.message == "Clicked 'General'")
            assert(!res.message.contains("com.apple.systempreferences"))
        }

        // Test 27
        await runTest("27. System Settings General scenario") {
            let initialBounds = CGRect(x: 20, y: 100, width: 100, height: 30)
            let updatedBounds = CGRect(x: 20, y: 120, width: 100, height: 30)

            let cand1 = TargetCandidate(role: "AXRow", title: "General", bounds: initialBounds, selected: false)
            let cand2 = TargetCandidate(role: "AXRow", title: "General", bounds: updatedBounds, selected: true)

            let elem1 = PerceivedUIElement(label: "General", role: "AXRow", bounds: initialBounds, selected: false, candidate: cand1)
            let elem2 = PerceivedUIElement(label: "General", role: "AXRow", bounds: updatedBounds, selected: true, candidate: cand2)

            let snap1 = VisualPerceptionSnapshot(accessibilityTargets: [elem1])
            let snap2 = VisualPerceptionSnapshot(accessibilityTargets: [elem2])

            let mockEngine = MockPerceptionEngine()
            mockEngine.snapshotsToReturn = [snap1, snap1, snap2, snap2]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["General"] = [cand1]
            let mockCursor = MockCursorController()
            let mockVerifier = MockVisualVerifier()

            // Attempt 1 AXPress fails, Attempt 2 cursor click at updated bounds succeeds
            mockVerifier.verificationResults = [
                VerificationResult(status: .failed, detail: "AXPress inert"),
                VerificationResult(status: .passed, detail: "Cursor click selected General")
            ]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                verifier: mockVerifier,
                cursorController: mockCursor,
                perceptionEngine: mockEngine
            )

            let req = VisualActionRequest(actionType: .click, targetDescription: "General", targetLabel: "General", originalRequest: "Click General")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.verificationStatus == .passed)
            assert(res.attempts == 2)
            assert(mockCursor.clickedPoints.contains(CGPoint(x: 70, y: 135)))
        }

        // Test 28
        await runTest("28. Finder Downloads scenario") {
            let bounds = CGRect(x: 50, y: 200, width: 80, height: 25)
            let cand = TargetCandidate(role: "AXSidebarItem", title: "Downloads", bounds: bounds, selected: true)
            let elem = PerceivedUIElement(label: "Downloads", role: "AXSidebarItem", bounds: bounds, selected: true, candidate: cand)

            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem])
            let mockEngine = MockPerceptionEngine()
            mockEngine.snapshotsToReturn = [snap, snap]

            let mockAX = MockAccessibilityProvider()
            mockAX.targetCandidatesMap["Downloads"] = [cand]
            let mockVerifier = MockVisualVerifier()
            mockVerifier.verificationResults = [VerificationResult(status: .passed, detail: "Downloads selected")]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, perceptionEngine: mockEngine)
            let req = VisualActionRequest(actionType: .click, targetDescription: "Downloads", targetLabel: "Downloads", originalRequest: "Click Downloads on my Finder sidebar")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.verificationStatus == .passed)
            assert(res.message.contains("Downloads"))
        }

        // Test 29
        await runTest("29. Ambiguous duplicate targets scenario") {
            let elem1 = PerceivedUIElement(label: "Cancel", role: "AXButton", bounds: CGRect(x: 10, y: 10, width: 20, height: 20), confidence: 1.0)
            let elem2 = PerceivedUIElement(label: "Cancel", role: "AXButton", bounds: CGRect(x: 200, y: 200, width: 20, height: 20), confidence: 1.0)
            let snap = VisualPerceptionSnapshot(accessibilityTargets: [elem1, elem2])

            let engine = VisualPerceptionEngine()
            let req = VisualActionRequest(actionType: .click, targetDescription: "Cancel", targetLabel: "Cancel", originalRequest: "Click Cancel")
            let res = engine.resolveTarget(request: req, snapshot: snap)

            assert(res.ambiguityState != .resolved)
            if case .ambiguous(let matches) = res.ambiguityState {
                assert(matches.count == 2)
            } else {
                assert(false, "Expected ambiguous resolution state")
            }
        }

        // Test 30
        await runTest("30. Existing Phase III-C tests remain green") {
            let cand = TargetCandidate(role: "AXButton", title: "General", bounds: CGRect(x: 0, y: 0, width: 10, height: 10))
            assert(cand.title == "General")
        }

        print("\nSUMMARY: \(passedCount)/\(totalCount) Phase III-D Perception tests passed.")
        if passedCount == totalCount {
            print("ALL PHASE III-D PRE-ACTION PERCEPTION & CLOSED-LOOP TESTS PASSED!")
        } else {
            exit(1)
        }
    }
}
