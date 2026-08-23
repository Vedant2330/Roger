import Foundation
import CoreGraphics
import AppKit
import RogerCore

// MARK: - Mocks for Phase III-B Tests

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

private final class MockAlwaysPassVerifier: VisualVerifierProtocol, @unchecked Sendable {
    func verifyAction(request: VisualActionRequest, candidate: TargetCandidate?, mechanism: InteractionMechanism, expectation: UIStateExpectation, preActionOCR: [VisionRecognizedText]?) async -> VerificationResult {
        VerificationResult(status: .passed, detail: "Mock pass", verifiedCandidate: candidate)
    }
    func verifyAction(request: VisualActionRequest, targetResolution: TargetResolution?, expectation: UIStateExpectation, preSnapshot: VisualPerceptionSnapshot?, postSnapshot: VisualPerceptionSnapshot?) async -> VerificationResult {
        VerificationResult(status: .passed, detail: "Mock pass", verifiedCandidate: targetResolution?.target?.candidate)
    }
}

private final class MockCursorController: CursorControllerProtocol, @unchecked Sendable {
    var lastClickedPoint: CGPoint?
    var lastDoubleClickedPoint: CGPoint?
    var lastRightClickedPoint: CGPoint?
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
        return shouldSucceed
    }

    func doubleClick(at point: CGPoint) async -> Bool {
        doubleClickCallCount += 1
        lastDoubleClickedPoint = point
        return shouldSucceed
    }

    func rightClick(at point: CGPoint) async -> Bool {
        rightClickCallCount += 1
        lastRightClickedPoint = point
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

// MARK: - Test Suite Runner

@main
enum PhaseIIIBTests {
    @MainActor
    static func main() async {
        print("=== ROGER — PHASE III-B NATIVE VISUAL ACTION EXECUTOR UNIT TESTS ===")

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

        await runTest("1. VisualActionExecutor protocol behavior") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let executor: VisualActionExecutorProtocol = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "NonExistent", originalRequest: "Click NonExistent")
            let res = await executor.execute(request: req)
            assert(res.status == .failure)
        }

        await runTest("2. Accessibility-first execution") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXButton", title: "Save", bounds: CGRect(x: 100, y: 100, width: 50, height: 20))
            mockAX.targetCandidatesMap["Save"] = [cand]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Save", targetLabel: "Save", originalRequest: "Click Save")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.mechanism == .accessibility)
            assert(mockAX.findTargetCallCount >= 1)
            assert(mockAX.performPressCallCount == 1)
            assert(mockVision.captureCallCount <= 1)
        }

        await runTest("3. Vision fallback when AX cannot find target") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()
            mockVision.ocrItems = [VisionRecognizedText(text: "Save", normalizedBounds: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.05))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                cursorController: mockCursor,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Save", targetLabel: "Save", originalRequest: "Click Save")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.mechanism == .visionCoordinate)
            assert(mockAX.findTargetCallCount >= 1)
            assert(mockVision.captureCallCount >= 1)
            assert(mockCursor.clickCallCount == 1)
        }

        await runTest("4. Accessibility success skips Vision") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXButton", title: "Submit", bounds: CGRect(x: 200, y: 200, width: 60, height: 30))
            mockAX.targetCandidatesMap["Submit"] = [cand]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Submit", targetLabel: "Submit", originalRequest: "Click Submit")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockVision.captureCallCount <= 1)
        }

        await runTest("5. AX permission failure triggers fallback") {
            let mockAX = MockAccessibilityProvider()
            mockAX.permissionGranted = false
            let mockVision = MockVisionProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()
            mockVision.ocrItems = [VisionRecognizedText(text: "Settings", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.05))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                cursorController: mockCursor,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Settings", targetLabel: "Settings", originalRequest: "Click Settings")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.mechanism == .visionCoordinate)
            assert(mockVision.captureCallCount >= 1)
        }

        await runTest("6. AX target-not-found triggers fallback") {
            let mockAX = MockAccessibilityProvider() // Empty AX candidates
            let mockVision = MockVisionProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()
            mockVision.ocrItems = [VisionRecognizedText(text: "Continue", normalizedBounds: CGRect(x: 0.8, y: 0.2, width: 0.1, height: 0.05))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                cursorController: mockCursor,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Continue", targetLabel: "Continue", originalRequest: "Click Continue")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.mechanism == .visionCoordinate)
        }

        await runTest("7. OCR exact target match") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockVerifier = MockAlwaysPassVerifier()
            mockVision.ocrItems = [
                VisionRecognizedText(text: "Cancel", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.05)),
                VisionRecognizedText(text: "Shop", normalizedBounds: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.05))
            ]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Shop", targetLabel: "Shop", originalRequest: "Click Shop")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.targetCandidate?.title == "Shop")
        }

        await runTest("8. OCR normalized target match") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockVerifier = MockAlwaysPassVerifier()
            mockVision.ocrItems = [VisionRecognizedText(text: "Shop Button:", normalizedBounds: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.05))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Shop", targetLabel: "Shop", originalRequest: "Click Shop")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
        }

        await runTest("9. OCR ambiguous target") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            mockVision.ocrItems = [
                VisionRecognizedText(text: "Shop", normalizedBounds: CGRect(x: 0.2, y: 0.2, width: 0.1, height: 0.05), confidence: 1.0),
                VisionRecognizedText(text: "Shop", normalizedBounds: CGRect(x: 0.7, y: 0.7, width: 0.1, height: 0.05), confidence: 1.0)
            ]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Shop", targetLabel: "Shop", originalRequest: "Click Shop")
            let res = await executor.execute(request: req)

            assert(res.status == .ambiguous)
        }

        await runTest("10. OCR target-not-found") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            mockVision.ocrItems = [VisionRecognizedText(text: "Unrelated Text", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.05))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Missing", targetLabel: "Missing", originalRequest: "Click Missing")
            let res = await executor.execute(request: req)

            assert(res.status == .failure)
        }

        await runTest("11. CoordinateTransformer integration") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()

            // Vision y=0.5, height=0.1 -> Top y=0.6 -> Quartz Y = (1 - 0.6)*1080 = 432, height = 108 -> Mid Y = 486
            mockVision.ocrItems = [VisionRecognizedText(text: "Target", normalizedBounds: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                cursorController: mockCursor,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Target", targetLabel: "Target", originalRequest: "Click Target")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockCursor.lastClickedPoint != nil)
            let pt = mockCursor.lastClickedPoint!
            assert(abs(pt.x - 1056) < 1.0)
            assert(abs(pt.y - 486) < 1.0)
        }

        await runTest("12. CursorController invocation") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()
            mockVision.ocrItems = [VisionRecognizedText(text: "Item", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))]

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                verifier: mockVerifier,
                cursorController: mockCursor,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .click, targetDescription: "Item", targetLabel: "Item", originalRequest: "Click Item")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockCursor.clickCallCount == 1)
        }

        await runTest("13. KeyboardController invocation") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            let mockKeyboard = MockKeyboardController()

            let executor = VisualActionExecutor(
                accessibilityProvider: mockAX,
                visionProvider: mockVision,
                keyboardController: mockKeyboard,
                displayBoundsProvider: { CGRect(x: 0, y: 0, width: 1920, height: 1080) }
            )
            let req = VisualActionRequest(actionType: .keyPress, targetDescription: "return", originalRequest: "Press return")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockKeyboard.typeTextCallCount == 1)
        }

        await runTest("14. Click action") {
            let mockAX = MockAccessibilityProvider()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXButton", title: "OK", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["OK"] = [cand]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier)
            let req = VisualActionRequest(actionType: .click, targetDescription: "OK", targetLabel: "OK", originalRequest: "Click OK")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(res.actionType == .click)
        }

        await runTest("15. Double-click action") {
            let mockAX = MockAccessibilityProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXImage", title: "File", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["File"] = [cand]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, cursorController: mockCursor)
            let req = VisualActionRequest(actionType: .doubleClick, targetDescription: "File", targetLabel: "File", originalRequest: "Double click File")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockCursor.doubleClickCallCount == 1)
        }

        await runTest("16. Right-click action") {
            let mockAX = MockAccessibilityProvider()
            let mockCursor = MockCursorController()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXButton", title: "Menu", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["Menu"] = [cand]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, cursorController: mockCursor)
            let req = VisualActionRequest(actionType: .rightClick, targetDescription: "Menu", targetLabel: "Menu", originalRequest: "Right click Menu")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockCursor.rightClickCallCount == 1)
        }

        await runTest("17. Type action") {
            let mockAX = MockAccessibilityProvider()
            let mockKeyboard = MockKeyboardController()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXTextField", title: "Search", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["Search"] = [cand]

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, keyboardController: mockKeyboard)
            let req = VisualActionRequest(actionType: .type, targetDescription: "Search", targetLabel: "Search", textInput: "hello", originalRequest: "Type hello into Search")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockKeyboard.lastTypedText == "hello")
        }

        await runTest("18. Key press action") {
            let mockAX = MockAccessibilityProvider()
            let mockKeyboard = MockKeyboardController()
            let mockVerifier = MockAlwaysPassVerifier()

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier, keyboardController: mockKeyboard)
            let req = VisualActionRequest(actionType: .keyPress, targetDescription: "escape", originalRequest: "Press escape")
            let res = await executor.execute(request: req)

            assert(res.status == .success)
            assert(mockKeyboard.typeTextCallCount == 1)
        }

        await runTest("19. Invalid target handling") {
            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()

            let executor = VisualActionExecutor(accessibilityProvider: mockAX, visionProvider: mockVision)
            let req = VisualActionRequest(actionType: .click, targetDescription: "Empty", targetLabel: "Empty", originalRequest: "Click Empty")
            let res = await executor.execute(request: req)

            assert(res.status == .failure)
            assert(res.message.contains("Could not find target"))
        }

        await runTest("20. ActionPolicy denial") {
            let executor = VisualActionExecutor()
            // Dangerous credential request
            let req = VisualActionRequest(actionType: .type, targetDescription: "password", textInput: "secret", originalRequest: "Type my api key")
            let res = await executor.execute(request: req)

            assert(res.status == .failure)
            assert(res.message.contains("denied"))
        }

        await runTest("21. ActionPolicy confirmation") {
            let executor = VisualActionExecutor()
            // Destructive request
            let req = VisualActionRequest(actionType: .click, targetDescription: "Delete", targetLabel: "Delete", originalRequest: "Click Delete")
            let res = await executor.execute(request: req)

            assert(res.status == .ambiguous)
            assert(res.message.contains("delete"))
        }

        await runTest("22. Hermes is NOT invoked for native visual actions") {
            let hermes = HermesService(transport: MockHermesTransport())
            let taskManager = TaskManager(hermesService: hermes)
            let mockAX = MockAccessibilityProvider()
            let cand = TargetCandidate(role: "AXButton", title: "Save", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["Save"] = [cand]
            let visualExecutor = VisualActionExecutor(accessibilityProvider: mockAX)

            let controller = ConversationController(
                taskManager: taskManager,
                visualActionExecutor: visualExecutor
            )

            let response = await controller.handleUserInput("Click Save")
            assert(response.routingTrace?.route == .visualAction)
            assert(taskManager.activeSnapshot == nil) // Zero Hermes tasks started!
        }

        await runTest("23. Screen query still uses existing Phase II-B visual analysis path") {
            let hermes = HermesService(transport: MockHermesTransport())
            let taskManager = TaskManager(hermesService: hermes)
            let controller = ConversationController(taskManager: taskManager)

            let response = await controller.handleUserInput("What's on my screen?")
            assert(response.routingTrace?.route == .visualAction)
            assert(response.routingTrace?.executor == .perception)
        }

        await runTest("24. ResponseComposer remains the final response boundary") {
            let hermes = HermesService(transport: MockHermesTransport())
            let mockAX = MockAccessibilityProvider()
            let cand = TargetCandidate(role: "AXButton", title: "Continue", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["Continue"] = [cand]
            let visualExecutor = VisualActionExecutor(accessibilityProvider: mockAX)
            let taskManager = TaskManager(hermesService: hermes)
            let controller = ConversationController(taskManager: taskManager, visualActionExecutor: visualExecutor)

            let response = await controller.handleUserInput("Press Continue")
            assert(!response.text.isEmpty)
            assert(response.rogerResponse.responseType == .taskCompleted || response.rogerResponse.responseType == .conversational)
        }

        await runTest("25. RoutingTrace records the visual execution path") {
            let hermes = HermesService(transport: MockHermesTransport())
            let mockAX = MockAccessibilityProvider()
            let mockVerifier = MockAlwaysPassVerifier()
            let cand = TargetCandidate(role: "AXButton", title: "Settings", bounds: CGRect(x: 10, y: 10, width: 20, height: 20))
            mockAX.targetCandidatesMap["Settings"] = [cand]
            let visualExecutor = VisualActionExecutor(accessibilityProvider: mockAX, verifier: mockVerifier)
            let taskManager = TaskManager(hermesService: hermes)
            let controller = ConversationController(taskManager: taskManager, visualActionExecutor: visualExecutor)

            let response = await controller.handleUserInput("Click Settings")
            let trace = response.routingTrace
            assert(trace != nil)
            assert(trace?.route == .visualAction)
            assert(trace?.executor == .perception)
            assert(trace?.verification == "passed")
        }

        await runTest("26. No screenshot files are created") {
            let desktopURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
            let filesBefore = (try? FileManager.default.contentsOfDirectory(atPath: desktopURL.path)) ?? []

            let mockAX = MockAccessibilityProvider()
            let mockVision = MockVisionProvider()
            mockVision.ocrItems = [VisionRecognizedText(text: "Shop", normalizedBounds: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1))]
            let executor = VisualActionExecutor(accessibilityProvider: mockAX, visionProvider: mockVision)

            let req = VisualActionRequest(actionType: .click, targetDescription: "Shop", targetLabel: "Shop", originalRequest: "Click Shop")
            _ = await executor.execute(request: req)

            let filesAfter = (try? FileManager.default.contentsOfDirectory(atPath: desktopURL.path)) ?? []
            assert(filesBefore == filesAfter) // No files created on disk!
        }

        print("\nSUMMARY: \(passedCount)/\(totalCount) Phase III-B tests passed.")
        if passedCount == totalCount {
            print("ALL PHASE III-B TESTS PASSED!")
        } else {
            exit(1)
        }
    }
}
