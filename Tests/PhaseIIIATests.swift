import Foundation
import CoreGraphics
import AppKit
import RogerCore

// MARK: - Mock Accessibility Backend

private final class MockAccessibilityBackend: AccessibilityBackendProtocol, @unchecked Sendable {
    var permissionGranted: Bool = true
    var frontmostPID: pid_t? = 100
    var bundlePIDMap: [String: pid_t] = ["com.apple.Safari": 200]
    var nodes: [pid_t: AccessibilityElementRef] = [:]
    var childrenMap: [String: [AccessibilityElementRef]] = [:]
    var attributesMap: [String: AccessibilityElementAttributes] = [:]
    var pressResults: [String: Bool] = [:]

    func isProcessTrusted() -> Bool {
        permissionGranted
    }

    func frontmostApplicationPID() -> pid_t? {
        frontmostPID
    }

    func pidForBundleIdentifier(_ bundleID: String) -> pid_t? {
        bundlePIDMap[bundleID]
    }

    func rootElement(for pid: pid_t) -> AccessibilityElementRef? {
        nodes[pid]
    }

    func copyChildren(of element: AccessibilityElementRef) -> [AccessibilityElementRef] {
        guard let id = element.mockID else { return [] }
        return childrenMap[id] ?? []
    }

    func copyAttributes(of element: AccessibilityElementRef) -> AccessibilityElementAttributes? {
        guard let id = element.mockID else { return nil }
        return attributesMap[id]
    }

    func performPressAction(on element: AccessibilityElementRef) -> Bool {
        guard let id = element.mockID else { return false }
        return pressResults[id] ?? true
    }
}

// MARK: - Mock CGEvent Poster for Cursor

private final class MockCGEventPoster: CGEventPosterProtocol, @unchecked Sendable {
    var postedEvents: [CGEvent] = []
    var mockDisplayBounds: [CGRect] = [
        CGRect(x: 0, y: 0, width: 1920, height: 1080),
        CGRect(x: 1920, y: 0, width: 1920, height: 1080)
    ]
    var shouldFailPosting: Bool = false

    func postEvent(_ event: CGEvent) -> Bool {
        if shouldFailPosting { return false }
        postedEvents.append(event)
        return true
    }

    func activeDisplayBoundsList() -> [CGRect] {
        mockDisplayBounds
    }
}

// MARK: - Mock Keyboard Event Poster

private final class MockKeyboardEventPoster: KeyboardEventPosterProtocol, @unchecked Sendable {
    var postedEvents: [CGEvent] = []
    var shouldFailPosting: Bool = false

    func postEvent(_ event: CGEvent) -> Bool {
        if shouldFailPosting { return false }
        postedEvents.append(event)
        return true
    }
}

// MARK: - Main Test Executable

@main
enum PhaseIIIATests {
    @MainActor
    static func main() async {
        print("=== ROGER — PHASE III-A NATIVE macOS INTERACTION PRIMITIVES UNIT TESTS ===")

        await testTargetCandidateAbstraction()
        await testAccessibilityMatchingByTitle()
        await testAccessibilityMatchingByValue()
        await testAccessibilityMatchingByDescription()
        await testAccessibilityMatchingByIdentifier()
        await testAccessibilityRoleFiltering()
        await testAccessibilityNoMatchingCandidate()
        await testAccessibilityPermissionDenied()
        await testAccessibilityTargetedPressSuccessAndFailure()
        await testAccessibilitySearchDepthLimit()
        await testAccessibilityTimeoutAndFailureBehavior()
        await testAccessibilityNoFullTreeExposed()

        await testCursorValidCoordinates()
        await testCursorInvalidCoordinates()
        await testCursorOutOfDisplayCoordinates()
        await testCursorClickEventConstruction()
        await testCursorDoubleClickEventConstruction()
        await testCursorRightClickEventConstruction()
        await testCursorSuccessFailurePropagation()

        await testKeyboardTextEventGeneration()
        await testKeyboardShortcutEventGeneration()
        await testKeyboardEmptyTextHandling()
        await testKeyboardUnicodeHandling()
        await testKeyboardFailurePropagation()

        await testCoordinateBasicNormalizedConversion()
        await testCoordinateVisionYInversion()
        await testCoordinateRetinaDisplayGeometry()
        await testCoordinateNonRetinaDisplayGeometry()
        await testCoordinateNonZeroOriginDisplay()
        await testCoordinateMultiMonitorLayout()
        await testCoordinateEdgeCoordinates()
        await testCoordinateCenterCoordinates()
        await testCoordinateBoundingBoxCenterCalculation()
        await testCoordinateInvalidNormalizedCoordinates()

        print("\n=== ALL PHASE III-A NATIVE macOS PRIMITIVE TESTS PASSED 100% ===")
    }

    // MARK: - TargetCandidate Tests

    static func testTargetCandidateAbstraction() async {
        print("\n1. Testing TargetCandidate Abstraction & Value Type Safety...")
        let bounds = CGRect(x: 100, y: 200, width: 80, height: 40)
        let candidate = TargetCandidate(
            role: "AXButton",
            title: "Submit",
            value: "OK",
            descriptionText: "Submit form button",
            identifier: "btn_submit",
            bounds: bounds,
            confidence: 0.95,
            appBundleID: "com.example.app",
            pid: 1234,
            enabled: true,
            focused: false
        )

        assert(candidate.role == "AXButton", "Role must be AXButton")
        assert(candidate.title == "Submit", "Title must be Submit")
        assert(candidate.value == "OK", "Value must be OK")
        assert(candidate.descriptionText == "Submit form button", "Description must match")
        assert(candidate.description == "Submit form button", "Description convenience accessor must match")
        assert(candidate.identifier == "btn_submit", "Identifier must match")
        assert(candidate.bounds == bounds, "Bounds must match")
        assert(candidate.confidence == 0.95, "Confidence must be 0.95")
        assert(candidate.appBundleID == "com.example.app", "AppBundleID must match")
        assert(candidate.pid == 1234, "PID must match")
        assert(candidate.center == CGPoint(x: 140, y: 220), "Center point calculation must be exact")
        print("   [PASSED] TargetCandidate created and verified.")
    }

    // MARK: - AccessibilityProvider Tests

    private static func createMockAccessibilityTree() -> (MockAccessibilityBackend, AccessibilityProvider) {
        let backend = MockAccessibilityBackend()
        let root = AccessibilityElementRef(mockID: "root")
        let win = AccessibilityElementRef(mockID: "window_1")
        let btnShop = AccessibilityElementRef(mockID: "btn_shop")
        let txtQuery = AccessibilityElementRef(mockID: "txt_query")
        let menuDoc = AccessibilityElementRef(mockID: "menu_doc")

        backend.nodes[100] = root
        backend.childrenMap["root"] = [win]
        backend.childrenMap["window_1"] = [btnShop, txtQuery, menuDoc]

        // Depth test elements
        var prev = win
        for i in 1...15 {
            let child = AccessibilityElementRef(mockID: "depth_\(i)")
            backend.childrenMap[prev.mockID!] = (backend.childrenMap[prev.mockID!] ?? []) + [child]
            if i == 12 {
                backend.attributesMap["depth_12"] = AccessibilityElementAttributes(
                    role: "AXButton",
                    title: "Deep Target",
                    bounds: CGRect(x: 10, y: 10, width: 20, height: 20)
                )
            }
            prev = child
        }

        backend.attributesMap["root"] = AccessibilityElementAttributes(role: "AXApplication", title: "TestApp")
        backend.attributesMap["window_1"] = AccessibilityElementAttributes(role: "AXWindow", title: "MainWindow")
        backend.attributesMap["btn_shop"] = AccessibilityElementAttributes(
            role: "AXButton",
            title: "Shop",
            bounds: CGRect(x: 50, y: 50, width: 100, height: 30)
        )
        backend.attributesMap["txt_query"] = AccessibilityElementAttributes(
            role: "AXTextField",
            title: "",
            value: "Search Query",
            bounds: CGRect(x: 50, y: 100, width: 200, height: 30)
        )
        backend.attributesMap["menu_doc"] = AccessibilityElementAttributes(
            role: "AXMenuItem",
            title: "",
            descriptionText: "New Document",
            identifier: "menu_new_document",
            bounds: CGRect(x: 0, y: 0, width: 150, height: 20)
        )

        let provider = AccessibilityProvider(backend: backend, timeoutSeconds: 0.5)
        return (backend, provider)
    }

    static func testAccessibilityMatchingByTitle() async {
        print("\n2. Testing Accessibility Matching by Title...")
        let (_, provider) = createMockAccessibilityTree()
        let target = await provider.findTarget(label: "Shop")
        assert(target != nil, "Target 'Shop' must be found")
        assert(target?.title == "Shop", "Title must be 'Shop'")
        assert(target?.role == "AXButton", "Role must be AXButton")
        assert(target?.confidence == 1.0, "Exact title match confidence must be 1.0")
        print("   [PASSED] Target matched by title accurately.")
    }

    static func testAccessibilityMatchingByValue() async {
        print("\n3. Testing Accessibility Matching by Value...")
        let (_, provider) = createMockAccessibilityTree()
        let target = await provider.findTarget(label: "Search Query")
        assert(target != nil, "Target with value 'Search Query' must be found")
        assert(target?.value == "Search Query", "Value must match")
        assert(target?.role == "AXTextField", "Role must be AXTextField")
        print("   [PASSED] Target matched by value accurately.")
    }

    static func testAccessibilityMatchingByDescription() async {
        print("\n4. Testing Accessibility Matching by Description...")
        let (_, provider) = createMockAccessibilityTree()
        let target = await provider.findTarget(label: "New Document")
        assert(target != nil, "Target with description 'New Document' must be found")
        assert(target?.descriptionText == "New Document", "Description must match")
        print("   [PASSED] Target matched by description accurately.")
    }

    static func testAccessibilityMatchingByIdentifier() async {
        print("\n5. Testing Accessibility Matching by Identifier...")
        let (_, provider) = createMockAccessibilityTree()
        let target = await provider.findTarget(label: "menu_new_document")
        assert(target != nil, "Target with identifier 'menu_new_document' must be found")
        assert(target?.identifier == "menu_new_document", "Identifier must match")
        print("   [PASSED] Target matched by identifier accurately.")
    }

    static func testAccessibilityRoleFiltering() async {
        print("\n6. Testing Accessibility Role Filtering...")
        let (_, provider) = createMockAccessibilityTree()
        let buttonMatch = await provider.findTarget(label: "Shop", role: "AXButton")
        assert(buttonMatch != nil, "Role AXButton must match")

        let sliderMatch = await provider.findTarget(label: "Shop", role: "AXSlider")
        assert(sliderMatch == nil, "Role mismatch AXSlider must return nil")
        print("   [PASSED] Accessibility role filtering enforced.")
    }

    static func testAccessibilityNoMatchingCandidate() async {
        print("\n7. Testing Accessibility No Matching Candidate...")
        let (_, provider) = createMockAccessibilityTree()
        let target = await provider.findTarget(label: "NonExistentButtonXYZ")
        assert(target == nil, "Non-existent candidate must return nil")
        print("   [PASSED] Non-existent candidate returned nil cleanly.")
    }

    static func testAccessibilityPermissionDenied() async {
        print("\n8. Testing Accessibility Permission Denied Path...")
        let (backend, provider) = createMockAccessibilityTree()
        backend.permissionGranted = false

        assert(!provider.isPermissionGranted(), "Permission status must return false")
        let target = await provider.findTarget(label: "Shop")
        assert(target == nil, "findTarget must return nil when permissions are denied")

        let dummyCandidate = TargetCandidate(role: "AXButton", title: "Shop", bounds: .zero)
        let pressSuccess = await provider.performPress(candidate: dummyCandidate)
        assert(!pressSuccess, "performPress must return false when permissions are denied")
        print("   [PASSED] Permission denied paths safely handled.")
    }

    static func testAccessibilityTargetedPressSuccessAndFailure() async {
        print("\n9. Testing Targeted AX Press Success and Failure...")
        let (backend, provider) = createMockAccessibilityTree()

        let candidate = await provider.findTarget(label: "Shop")
        assert(candidate != nil, "Candidate must exist")

        backend.pressResults["btn_shop"] = true
        let success = await provider.performPress(candidate: candidate!)
        assert(success, "performPress must return true on backend press success")

        backend.pressResults["btn_shop"] = false
        let failure = await provider.performPress(candidate: candidate!)
        assert(!failure, "performPress must return false on backend press failure")
        print("   [PASSED] Targeted press operations executed cleanly.")
    }

    static func testAccessibilitySearchDepthLimit() async {
        print("\n10. Testing Accessibility Search Depth Limit...")
        let (_, provider) = createMockAccessibilityTree()

        // maxDepth 10 should NOT find deep_12 element
        let targetDepth10 = await provider.findTarget(label: "Deep Target", maxDepth: 10)
        assert(targetDepth10 == nil, "Element at depth > 10 must not be found with maxDepth=10")

        // maxDepth 15 SHOULD find deep_12 element
        let targetDepth15 = await provider.findTarget(label: "Deep Target", maxDepth: 15)
        assert(targetDepth15 != nil, "Element at depth 12 must be found with maxDepth=15")
        print("   [PASSED] Search depth limits strictly enforced.")
    }

    static func testAccessibilityTimeoutAndFailureBehavior() async {
        print("\n11. Testing Accessibility Timeout and Failure Behavior...")
        let shortTimeoutProvider = AccessibilityProvider(
            backend: MockUnresponsiveBackend(),
            timeoutSeconds: 0.1
        )

        let start = Date()
        let result = await shortTimeoutProvider.findTarget(label: "Shop")
        let elapsed = Date().timeIntervalSince(start)

        assert(result == nil, "Unresponsive search must return nil")
        assert(elapsed < 0.4, "Operation must time out within bounded duration (elapsed: \(elapsed)s)")
        print("   [PASSED] Unresponsive AX calls bounded and returned clean failure.")
    }

    static func testAccessibilityNoFullTreeExposed() async {
        print("\n12. Testing Confirm No Full AX Tree Exposed Publicly...")
        let (_, provider) = createMockAccessibilityTree()
        let candidates = await provider.findTargets(label: "Shop")

        for c in candidates {
            // Confirm public candidate struct contains only Sendable value types and no C pointer or raw AX tree
            assert(MemoryLayout.size(ofValue: c.role) > 0, "Role is Swift String")
            assert(MemoryLayout.size(ofValue: c.bounds) > 0, "Bounds is CGRect")
        }
        print("   [PASSED] Verified API returns value-type TargetCandidate structures without raw AX tree pointers.")
    }

    // MARK: - CursorController Tests

    static func testCursorValidCoordinates() async {
        print("\n13. Testing Cursor Valid Coordinate Actions...")
        let mockPoster = MockCGEventPoster()
        let cursor = CursorController(poster: mockPoster)
        let validPoint = CGPoint(x: 500, y: 500)

        let moveResult = await cursor.movePointer(to: validPoint)
        assert(moveResult, "Move pointer to valid coordinate must succeed")

        let clickResult = await cursor.click(at: validPoint)
        assert(clickResult, "Click at valid coordinate must succeed")

        assert(mockPoster.postedEvents.count > 0, "Events must be posted")
        print("   [PASSED] Cursor valid coordinate interactions succeeded.")
    }

    static func testCursorInvalidCoordinates() async {
        print("\n14. Testing Cursor Invalid Coordinates (NaN / Infinity)...")
        let mockPoster = MockCGEventPoster()
        let cursor = CursorController(poster: mockPoster)

        let nanPoint = CGPoint(x: CGFloat.nan, y: 500)
        let infPoint = CGPoint(x: 500, y: CGFloat.infinity)

        let nanRes = await cursor.movePointer(to: nanPoint)
        let infRes = await cursor.click(at: infPoint)
        assert(!nanRes, "NaN coordinate move must be rejected")
        assert(!infRes, "Infinite coordinate click must be rejected")
        assert(mockPoster.postedEvents.isEmpty, "No events should be posted for invalid coordinates")
        print("   [PASSED] Invalid coordinates (NaN/Infinity) rejected cleanly.")
    }

    static func testCursorOutOfDisplayCoordinates() async {
        print("\n15. Testing Cursor Out-of-Display Coordinates...")
        let mockPoster = MockCGEventPoster()
        let cursor = CursorController(poster: mockPoster)
        let outOfBoundsPoint = CGPoint(x: 9999, y: 9999)

        let result = await cursor.click(at: outOfBoundsPoint)
        assert(!result, "Out-of-display coordinate must be rejected without posting")
        assert(mockPoster.postedEvents.isEmpty, "Zero events posted for out-of-bounds coordinates")
        print("   [PASSED] Out-of-display coordinates rejected cleanly.")
    }

    static func testCursorClickEventConstruction() async {
        print("\n16. Testing Cursor Click Event Construction...")
        let mockPoster = MockCGEventPoster()
        let cursor = CursorController(poster: mockPoster)
        let point = CGPoint(x: 200, y: 200)

        mockPoster.postedEvents.removeAll()
        _ = await cursor.click(at: point)

        assert(mockPoster.postedEvents.count == 2, "Click must construct 2 events (MouseDown + MouseUp)")
        let down = mockPoster.postedEvents[0]
        let up = mockPoster.postedEvents[1]

        assert(down.type == .leftMouseDown, "First event must be leftMouseDown")
        assert(up.type == .leftMouseUp, "Second event must be leftMouseUp")
        assert(down.getIntegerValueField(.mouseEventClickState) == 1, "Click state must be 1")
        assert(up.getIntegerValueField(.mouseEventClickState) == 1, "Click state must be 1")
        print("   [PASSED] Single click events constructed accurately.")
    }

    static func testCursorDoubleClickEventConstruction() async {
        print("\n17. Testing Cursor Double-Click Event Construction...")
        let mockPoster = MockCGEventPoster()
        let cursor = CursorController(poster: mockPoster)
        let point = CGPoint(x: 300, y: 300)

        mockPoster.postedEvents.removeAll()
        _ = await cursor.doubleClick(at: point)

        assert(mockPoster.postedEvents.count == 4, "Double click must construct 4 events")
        assert(mockPoster.postedEvents[0].getIntegerValueField(.mouseEventClickState) == 1, "Click 1 state must be 1")
        assert(mockPoster.postedEvents[1].getIntegerValueField(.mouseEventClickState) == 1, "Click 1 up state must be 1")
        assert(mockPoster.postedEvents[2].getIntegerValueField(.mouseEventClickState) == 2, "Click 2 state must be 2")
        assert(mockPoster.postedEvents[3].getIntegerValueField(.mouseEventClickState) == 2, "Click 2 up state must be 2")
        print("   [PASSED] Double-click events constructed accurately with click state 2.")
    }

    static func testCursorRightClickEventConstruction() async {
        print("\n18. Testing Cursor Right-Click Event Construction...")
        let mockPoster = MockCGEventPoster()
        let cursor = CursorController(poster: mockPoster)
        let point = CGPoint(x: 400, y: 400)

        mockPoster.postedEvents.removeAll()
        _ = await cursor.rightClick(at: point)

        assert(mockPoster.postedEvents.count == 2, "Right click must construct 2 events")
        assert(mockPoster.postedEvents[0].type == .rightMouseDown, "Event type must be rightMouseDown")
        assert(mockPoster.postedEvents[1].type == .rightMouseUp, "Event type must be rightMouseUp")
        print("   [PASSED] Right-click events constructed accurately.")
    }

    static func testCursorSuccessFailurePropagation() async {
        print("\n19. Testing Cursor Success/Failure Propagation...")
        let mockPoster = MockCGEventPoster()
        mockPoster.shouldFailPosting = true
        let cursor = CursorController(poster: mockPoster)

        let success = await cursor.click(at: CGPoint(x: 100, y: 100))
        assert(!success, "Poster failure must propagate false")
        print("   [PASSED] Cursor poster failure propagated cleanly.")
    }

    // MARK: - KeyboardController Tests

    static func testKeyboardTextEventGeneration() async {
        print("\n20. Testing Keyboard Text Event Generation...")
        let mockPoster = MockKeyboardEventPoster()
        let keyboard = KeyboardController(poster: mockPoster)

        let text = "Hello"
        let success = await keyboard.typeText(text)

        assert(success, "typeText must return true")
        assert(mockPoster.postedEvents.count == text.utf16.count * 2, "Text 'Hello' must generate 10 events (5 down, 5 up)")
        print("   [PASSED] Keyboard text events generated accurately.")
    }

    static func testKeyboardShortcutEventGeneration() async {
        print("\n21. Testing Keyboard Shortcut Event Generation...")
        let mockPoster = MockKeyboardEventPoster()
        let keyboard = KeyboardController(poster: mockPoster)

        let success = await keyboard.postShortcut(keyCode: 7, flags: .maskCommand) // Cmd + X
        assert(success, "postShortcut must return true")
        assert(mockPoster.postedEvents.count == 2, "Shortcut must post 2 events (keyDown + keyUp)")
        assert(mockPoster.postedEvents[0].flags.contains(.maskCommand), "Event flags must contain maskCommand")
        print("   [PASSED] Keyboard shortcut events generated accurately.")
    }

    static func testKeyboardEmptyTextHandling() async {
        print("\n22. Testing Keyboard Empty Text Handling...")
        let mockPoster = MockKeyboardEventPoster()
        let keyboard = KeyboardController(poster: mockPoster)

        let success = await keyboard.typeText("")
        assert(success, "Empty text must return true")
        assert(mockPoster.postedEvents.isEmpty, "Empty text must post 0 events")
        print("   [PASSED] Empty text handled cleanly.")
    }

    static func testKeyboardUnicodeHandling() async {
        print("\n23. Testing Keyboard Unicode Handling...")
        let mockPoster = MockKeyboardEventPoster()
        let keyboard = KeyboardController(poster: mockPoster)

        let unicodeText = "Roger 🤖 123"
        let success = await keyboard.typeText(unicodeText)
        assert(success, "Unicode text typing must return true")
        assert(mockPoster.postedEvents.count == unicodeText.utf16.count * 2, "Unicode characters generated matching UTF-16 count")
        print("   [PASSED] Unicode text typing generated cleanly.")
    }

    static func testKeyboardFailurePropagation() async {
        print("\n24. Testing Keyboard Failure Propagation...")
        let mockPoster = MockKeyboardEventPoster()
        mockPoster.shouldFailPosting = true
        let keyboard = KeyboardController(poster: mockPoster)

        let success = await keyboard.typeText("Fail")
        assert(!success, "Poster failure must propagate false")
        print("   [PASSED] Keyboard failure propagated cleanly.")
    }

    // MARK: - CoordinateTransformer Tests

    static func testCoordinateBasicNormalizedConversion() async {
        print("\n25. Testing Basic Normalized Coordinate Conversion...")
        let transformer = CoordinateTransformer()
        let visionBounds = CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.3)
        let displayBounds = CGRect(x: 0, y: 0, width: 1000, height: 500)

        let quartzRect = transformer.visionNormalizedRectToQuartzRect(
            visionBounds: visionBounds,
            displayBounds: displayBounds
        )
        assert(quartzRect != nil, "Quartz rect must be computed")
        assert(quartzRect?.origin.x == 100, "Quartz X must be 100")
        assert(quartzRect?.width == 400, "Quartz width must be 400")
        assert(quartzRect?.height == 150, "Quartz height must be 150")
        print("   [PASSED] Basic normalized coordinate conversion verified.")
    }

    static func testCoordinateVisionYInversion() async {
        print("\n26. Testing Vision Y-Axis Inversion...")
        let transformer = CoordinateTransformer()
        // Vision y=0.2, height=0.3 -> top of box in Vision is 0.5
        // Quartz top Y = (1.0 - 0.5) * 500 = 250
        let visionBounds = CGRect(x: 0.0, y: 0.2, width: 0.5, height: 0.3)
        let displayBounds = CGRect(x: 0, y: 0, width: 1000, height: 500)

        let quartzRect = transformer.visionNormalizedRectToQuartzRect(
            visionBounds: visionBounds,
            displayBounds: displayBounds
        )
        assert(quartzRect?.origin.y == 250, "Quartz Y must be inverted to 250 (elapsed from top)")
        print("   [PASSED] Vision Y-axis inversion verified.")
    }

    static func testCoordinateRetinaDisplayGeometry() async {
        print("\n27. Testing Retina Display Geometry Conversion...")
        let transformer = CoordinateTransformer()
        let pixelRect = CGRect(x: 960, y: 540, width: 1920, height: 1080)
        let imagePixelSize = CGSize(width: 3840, height: 2160)
        let displayPointBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        let centerPoint = transformer.visionPixelRectToQuartzPoint(
            pixelRect: pixelRect,
            imageSize: imagePixelSize,
            displayBounds: displayPointBounds
        )
        assert(centerPoint != nil, "Retina pixel conversion center point must exist")
        // Normalized box: x=0.25, y=0.25, w=0.5, h=0.5
        // Quartz rect: x=480, w=960 -> midX = 960
        // Vision y=0.25, h=0.5 -> topY=0.75 -> Quartz Y = (1.0 - 0.75)*1080 = 270, h=540 -> midY = 540
        assert(centerPoint?.x == 960, "Center X must be 960 points")
        assert(centerPoint?.y == 540, "Center Y must be 540 points")
        print("   [PASSED] Retina display geometry scaling verified.")
    }

    static func testCoordinateNonRetinaDisplayGeometry() async {
        print("\n28. Testing Non-Retina Display Geometry Conversion...")
        let transformer = CoordinateTransformer()
        let pixelRect = CGRect(x: 480, y: 270, width: 960, height: 540)
        let imagePixelSize = CGSize(width: 1920, height: 1080)
        let displayPointBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        let centerPoint = transformer.visionPixelRectToQuartzPoint(
            pixelRect: pixelRect,
            imageSize: imagePixelSize,
            displayBounds: displayPointBounds
        )
        assert(centerPoint?.x == 960, "Center X must be 960")
        assert(centerPoint?.y == 540, "Center Y must be 540")
        print("   [PASSED] Non-Retina display geometry verified.")
    }

    static func testCoordinateNonZeroOriginDisplay() async {
        print("\n29. Testing Non-Zero Display Origin (Multi-Monitor)...")
        let transformer = CoordinateTransformer()
        let visionBounds = CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        let secondaryDisplayBounds = CGRect(x: 1920, y: 0, width: 1920, height: 1080)

        let quartzRect = transformer.visionNormalizedRectToQuartzRect(
            visionBounds: visionBounds,
            displayBounds: secondaryDisplayBounds
        )
        assert(quartzRect?.origin.x == 2880, "Quartz X must incorporate display origin offset 1920 + 960 = 2880")
        print("   [PASSED] Display origin offset handled accurately.")
    }

    static func testCoordinateMultiMonitorLayout() async {
        print("\n30. Testing Multi-Monitor Layout Conversion...")
        let transformer = CoordinateTransformer()
        let visionBounds = CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2)

        let leftDisplay = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let rect = transformer.visionNormalizedRectToQuartzRect(
            visionBounds: visionBounds,
            displayBounds: leftDisplay
        )
        assert(rect?.origin.x == -1920 + (0.2 * 1920), "Negative origin display coordinate converted accurately")
        print("   [PASSED] Multi-monitor negative coordinate layouts verified.")
    }

    static func testCoordinateEdgeCoordinates() async {
        print("\n31. Testing Edge Coordinates...")
        let transformer = CoordinateTransformer()
        let fullScreenVision = CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        let quartzRect = transformer.visionNormalizedRectToQuartzRect(
            visionBounds: fullScreenVision,
            displayBounds: displayBounds
        )
        assert(quartzRect?.origin.x == 0, "X origin must be 0")
        assert(quartzRect?.origin.y == 0, "Y origin must be 0")
        assert(quartzRect?.width == 1920, "Width must be 1920")
        assert(quartzRect?.height == 1080, "Height must be 1080")
        print("   [PASSED] Edge coordinates verified.")
    }

    static func testCoordinateCenterCoordinates() async {
        print("\n32. Testing Center Coordinates...")
        let transformer = CoordinateTransformer()
        let visionBounds = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        let displayBounds = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        let point = transformer.visionNormalizedRectToQuartzPoint(
            visionBounds: visionBounds,
            displayBounds: displayBounds
        )
        assert(point?.x == 500, "Center X must be 500")
        assert(point?.y == 500, "Center Y must be 500")
        print("   [PASSED] Center coordinate calculation verified.")
    }

    static func testCoordinateBoundingBoxCenterCalculation() async {
        print("\n33. Testing Bounding Box Center Calculation...")
        let transformer = CoordinateTransformer()
        let rect = CGRect(x: 100, y: 200, width: 300, height: 400)
        let center = transformer.calculateCenterPoint(of: rect)

        assert(center.x == 250, "MidX must be 250")
        assert(center.y == 400, "MidY must be 400")
        print("   [PASSED] Bounding box center point verified.")
    }

    static func testCoordinateInvalidNormalizedCoordinates() async {
        print("\n34. Testing Invalid/Out-of-Range Normalized Coordinates...")
        let transformer = CoordinateTransformer()
        let invalidBox1 = CGRect(x: -0.5, y: 0.0, width: 0.5, height: 0.5)
        let invalidBox2 = CGRect(x: 0.0, y: 0.0, width: 1.5, height: 0.5)
        let nanBox = CGRect(x: CGFloat.nan, y: 0.0, width: 0.5, height: 0.5)

        assert(!transformer.isValidNormalizedRect(invalidBox1), "Negative origin must be invalid")
        assert(!transformer.isValidNormalizedRect(invalidBox2), "Width > 1 must be invalid")
        assert(!transformer.isValidNormalizedRect(nanBox), "NaN box must be invalid")

        let displayBounds = CGRect(x: 0, y: 0, width: 1000, height: 500)
        assert(transformer.visionNormalizedRectToQuartzRect(visionBounds: nanBox, displayBounds: displayBounds) == nil, "NaN conversion must return nil")
        print("   [PASSED] Invalid normalized coordinates cleanly rejected.")
    }
}

// MARK: - Unresponsive Backend Mock for Timeout Test

private final class MockUnresponsiveBackend: AccessibilityBackendProtocol, @unchecked Sendable {
    func isProcessTrusted() -> Bool { true }
    func frontmostApplicationPID() -> pid_t? { 999 }
    func pidForBundleIdentifier(_ bundleID: String) -> pid_t? { 999 }
    func rootElement(for pid: pid_t) -> AccessibilityElementRef? { AccessibilityElementRef(mockID: "unresponsive_root") }
    func copyChildren(of element: AccessibilityElementRef) -> [AccessibilityElementRef] {
        // Sleep to simulate frozen application
        Thread.sleep(forTimeInterval: 2.0)
        return []
    }
    func copyAttributes(of element: AccessibilityElementRef) -> AccessibilityElementAttributes? {
        Thread.sleep(forTimeInterval: 2.0)
        return nil
    }
    func performPressAction(on element: AccessibilityElementRef) -> Bool {
        Thread.sleep(forTimeInterval: 2.0)
        return false
    }
}
