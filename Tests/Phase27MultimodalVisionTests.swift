import Foundation
import RogerCore
import CoreGraphics

@main
struct Phase27MultimodalVisionTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase 2.7 Multimodal Vision & Semantic Perception Unit Tests ===")
        fflush(stdout)

        await testSemanticVisualInspectionRequestReachesSemanticVisionGateway()
        await testScreenshotImageIsPassedToSemanticVisionLayer()
        await testSemanticPromptIsPreserved()
        await testOCROnlyOutputIsNotUsedAsFinalSemanticResponse()
        await testMultimodalSemanticResponseReachesResponseComposer()
        await testVisualInspectionNeverRoutesToVisualActionExecutor()
        await testVisionGatewayFailureProducesGracefulFallback()
        await testEmptySemanticResponseIsHandledSafely()
        await testPhase25VisualRoutingRegression()

        print("\n=== ALL PHASE 2.7 MULTIMODAL VISION TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    // Helper to create synthetic test CGImage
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
        context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        return context.makeImage()!
    }

    // Helper to create SUT with mocks
    @MainActor
    private static func makeSUT(
        mockVisionResult: String = "You're currently viewing ChatGPT with a navigation sidebar on the left and a Terminal window behind it."
    ) -> (ConversationController, MockMultimodalVisionGateway, MockVisualActionExecutor) {
        let taskManager = TaskManager(hermesService: HermesService(transport: TestMockHermesTransport()))
        let mockGateway = MockOmniRouteGateway { req in
            ConversationDecision(
                intent: .executionTaskProposal,
                conversationalResponse: nil,
                proposedAction: .visualInspection(prompt: req.userInput)
            )
        }
        let mockVisionGateway = MockMultimodalVisionGateway()
        mockVisionGateway.mockResult = mockVisionResult
        let mockVisualExec = MockVisualActionExecutor()

        let controller = ConversationController(
            taskManager: taskManager,
            omniRouteGateway: mockGateway,
            visualActionExecutor: mockVisualExec,
            multimodalVisionGateway: mockVisionGateway,
            screenCaptureHandler: { createTestCGImage() }
        )

        return (controller, mockVisionGateway, mockVisualExec)
    }

    // 1. Semantic visual inspection request reaches semantic vision gateway
    @MainActor
    private static func testSemanticVisualInspectionRequestReachesSemanticVisionGateway() async {
        print("1. testSemanticVisualInspectionRequestReachesSemanticVisionGateway...")
        let (controller, mockVisionGateway, _) = makeSUT()

        _ = await controller.handleUserInput("Can you tell me what all is there on my screen?")

        assert(mockVisionGateway.recordedPrompts.count == 1, "Vision gateway was called exactly once")
        assert(mockVisionGateway.recordedPrompts.first == "Can you tell me what all is there on my screen?", "Original query reached vision gateway")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 2. Screenshot image is passed to the semantic vision layer
    @MainActor
    private static func testScreenshotImageIsPassedToSemanticVisionLayer() async {
        print("2. testScreenshotImageIsPassedToSemanticVisionLayer...")
        let (controller, mockVisionGateway, _) = makeSUT()

        _ = await controller.handleUserInput("What's on my screen?")

        assert(mockVisionGateway.recordedImages.count == 1, "Captured screen image passed to vision gateway")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 3. Semantic prompt is preserved
    @MainActor
    private static func testSemanticPromptIsPreserved() async {
        print("3. testSemanticPromptIsPreserved...")
        let (controller, mockVisionGateway, _) = makeSUT()

        let userPrompt = "What application am I currently using?"
        _ = await controller.handleUserInput(userPrompt)

        assert(mockVisionGateway.recordedPrompts.first == userPrompt, "Prompt matches user request")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 4. OCR-only output is NOT used as the final semantic response when multimodal reasoning succeeds
    @MainActor
    private static func testOCROnlyOutputIsNotUsedAsFinalSemanticResponse() async {
        print("4. testOCROnlyOutputIsNotUsedAsFinalSemanticResponse...")
        let (controller, _, _) = makeSUT(mockVisionResult: "You're currently looking at Xcode with a Swift file open.")

        let response = await controller.handleUserInput("What's on my screen?")
        let text = response.rogerResponse.displayText

        assert(!text.contains("On your screen, I can read:"), "OCR dump prefix must NOT be used")
        assert(text.contains("Xcode"), "Semantic vision output reached final response")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 5. Multimodal semantic response reaches ResponseComposer
    @MainActor
    private static func testMultimodalSemanticResponseReachesResponseComposer() async {
        print("5. testMultimodalSemanticResponseReachesResponseComposer...")
        let (controller, _, _) = makeSUT(mockVisionResult: "The active screen shows Safari open to apple.com.")

        let response = await controller.handleUserInput("Inspect my screen")

        assert(response.rogerResponse.displayText.contains("Done, sir.") || response.rogerResponse.displayText.contains("Safari"), "Wrapped cleanly via ResponseComposer")
        assert(response.rogerResponse.spokenText.contains("Safari"), "Spoken text contains semantic response")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 6. VisualInspection never routes to VisualActionExecutor
    @MainActor
    private static func testVisualInspectionNeverRoutesToVisualActionExecutor() async {
        print("6. testVisualInspectionNeverRoutesToVisualActionExecutor...")
        let (controller, _, mockVisualExec) = makeSUT()

        _ = await controller.handleUserInput("Can you tell me what all is there on my screen?")

        assert(!mockVisualExec.didExecuteVisualAction, "VisualActionExecutor MUST NOT be invoked for semantic screen inspection")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 7. Vision gateway failure produces graceful fallback
    @MainActor
    private static func testVisionGatewayFailureProducesGracefulFallback() async {
        print("7. testVisionGatewayFailureProducesGracefulFallback...")
        let (controller, mockVisionGateway, _) = makeSUT()
        mockVisionGateway.shouldFail = true

        let response = await controller.handleUserInput("What's on my screen?")
        let text = response.rogerResponse.displayText

        assert(text.contains("semantic visual analysis is currently unavailable") || text.contains("unavailable"), "Graceful fallback returned on vision failure")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 8. Empty semantic response is handled safely
    @MainActor
    private static func testEmptySemanticResponseIsHandledSafely() async {
        print("8. testEmptySemanticResponseIsHandledSafely...")
        let (controller, mockVisionGateway, _) = makeSUT()
        mockVisionGateway.mockResult = "   "

        let response = await controller.handleUserInput("What's on my screen?")
        let text = response.rogerResponse.displayText

        assert(!text.isEmpty, "Response text must not be empty")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 9. Phase 2.5 visual routing regression test remains passing
    @MainActor
    private static func testPhase25VisualRoutingRegression() async {
        print("9. testPhase25VisualRoutingRegression...")
        let (controller, mockVisionGateway, _) = makeSUT()

        let r1 = await controller.handleUserInput("Can you tell me what all is there on my screen?")
        let r2 = await controller.handleUserInput("What is on my screen right now?")

        assert(mockVisionGateway.recordedPrompts.count == 2, "Both queries routed to semantic vision inspection")
        assert(r1.routingTrace?.route == .visualAction, "Route is .visualAction")
        assert(r2.routingTrace?.route == .visualAction, "Route is .visualAction")
        print("   [PASSED]")
        fflush(stdout)
    }
}

// MARK: - Mocks for Testing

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
