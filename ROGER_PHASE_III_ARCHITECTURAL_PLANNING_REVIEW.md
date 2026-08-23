   # ROGER — PHASE III ARCHITECTURAL PLANNING REVIEW & BLUEPRINT
**Target System:** Visual Action, Native macOS Desktop Automation, & Closed-Loop Execution Layer  
**Audit Baseline:** Post-Phase-II-B Hardened & Verified State  
**Audit Date:** Thu Aug 20 2026  

---

## 1. ARCHITECTURAL EVALUATION & ANSWERS TO THE 20 REVIEW QUESTIONS

### Q1: Is this architecture sound?
**YES.** The proposed architecture is sound, modular, and respects Roger's core principles. It establishes a strict hierarchy:
* **OmniRouter** routes intents.
* **ActionPolicy** evaluates safety and risk before any action occurs.
* **AccessibilityProvider** acts as the fast, native, targeted execution path (<5ms).
* **ScreenCaptureKit + Vision OCR** acts as the non-polluting visual perception fallback.
* **CursorController / KeyboardController** perform physical OS interactions.
* **VisualVerifier** confirms state changes.
* **ResponseComposer** retains sole ownership of presentation (`displayText` vs `spokenText`).
* **Hermes** remains isolated for complex, multi-step web research and browser automation tasks.

---

### Q2: What would you change before implementation?
1. **Encapsulate UI Elements:** Never expose raw `AXUIElement` pointer handles across module boundaries. Wrap all UI targets in a thread-safe, value-typed `TargetCandidate` struct.
2. **Impose Strict AX Timeout Bounds:** Wrap all `AXUIElement` queries with a 500ms timeout boundary so that frozen or unresponsive target applications cannot hang Roger's main execution loop.
3. **Formalize Coordinate Transformer:** Standardize all coordinates into AppKit screen points (Quartz top-left origin) before handing coordinates to `CursorController`.

---

### Q3: Should AccessibilityProvider expose AXUIElement objects directly, or return a safer abstraction such as TargetCandidate?
**TargetCandidate abstraction.** Exposing raw `AXUIElement` pointers across modules risks memory leaks, thread safety violations on background threads, and couples callers directly to C-based Accessibility APIs. `TargetCandidate` provides a clean, Sendable Swift contract:
```swift
public struct TargetCandidate: Equatable, Sendable {
    public let id: UUID
    public let role: String           // e.g. "AXButton", "AXMenuItem"
    public let title: String          // e.g. "Shop", "New Document"
    public let bounds: CGRect         // Screen coordinates (Quartz points)
    public let confidence: Float       // 1.0 for exact AX, <1.0 for Vision OCR
    public let appBundleID: String?
    public let pid: pid_t?
}
```

---

### Q4: How should targeted AX lookup work without dumping the entire AX tree?
Query `AXUIElementCopyAttributeValue` for `kAXWindowsAttribute` on the active application (`NSWorkspace.shared.frontmostApplication`). Perform a targeted depth-first search (DFS) with a maximum depth limit (e.g. 10 levels) matching specific requested attributes (`kAXTitleAttribute`, `kAXDescriptionAttribute`, `kAXValueAttribute`, `kAXRoleAttribute`). Stop traversal immediately upon finding matching candidates, returning `[TargetCandidate]`. The full tree is never logged or injected into the conversational context.

---

### Q5: How should Roger decide when Accessibility has "failed" and Vision should take over?
Accessibility is marked as "failed" for a given turn if:
1. `AXIsProcessTrusted()` returns `false` (permission denied).
2. Target application is non-accessible (e.g., custom canvas, video game, web view without AX nodes).
3. Targeted AX search returns 0 matching candidates within 500ms.
4. `AXUIElementPerformAction(kAXPressAction)` returns an error code (e.g., `kAXErrorCannotComplete`, `kAXErrorActionUnsupported`).

When any of these conditions occur, `VisualActionExecutor` seamlessly invokes the **ScreenCaptureKit + Vision OCR fallback path**.

---

### Q6: How should visual target identification work?
1. `ScreenCaptureKit` captures the target display in-memory (`captureScreenExcludingRoger()`).
2. `VNRecognizeTextRequest` runs on the `CGImage`.
3. `VisionProvider` filters `VNRecognizedTextObservation` items matching the target label.
4. For each match, `observation.boundingBox` (normalized `0.0...1.0` with bottom-left origin) is converted by `CoordinateTransformer` into Quartz screen points (`CGRect` with top-left origin).
5. Returns a `TargetCandidate` containing the target bounding box and center `CGPoint`.

---

### Q7: Should Vision OCR alone be responsible for target localization, or should a future multimodal vision provider be anticipated?
`VisionProvider` should be defined as a protocol accepting `prompt` and `cgImage`, returning `[TargetCandidate]`. The initial implementation uses Apple's on-device `VNRecognizeTextRequest` (fast, local, 0-cost). Because it is protocol-based, a local multimodal model (e.g. LLaVA / Florence-2) or remote vision endpoint can be plugged in seamlessly in future phases without altering `VisualActionExecutor`.

---

### Q8: How should coordinate transformation handle Retina and multiple monitors?
`CoordinateTransformer` maps normalized Vision bounding box `(x, y, w, h)` to Quartz global screen points:
* Quartz origin is top-left `(0,0)` of primary display (`CGMainDisplayID()`).
* Vision origin is bottom-left `(0,0)` of the captured display image.
* `screenY = displayBounds.origin.y + (displayBounds.height * (1.0 - (visionY + visionHeight)))`
* `screenX = displayBounds.origin.x + (displayBounds.width * visionX)`
* **Retina scaling** (`2x` physical pixels vs `1x` logical points) is handled by using `SCDisplay` logical point dimensions rather than physical pixel counts.

---

### Q9: How should CursorController be sandboxed/safety-gated?
* `CursorController` acts strictly as an execution primitive for `CGEventCreateMouseEvent` and `CGEventPost`.
* It has zero decision-making logic.
* It requires prior authorization from `ActionPolicy` before executing any click.
* It validates that click coordinates fall strictly within the bounds of active physical displays (`NSScreen.screens`), rejecting out-of-bounds inputs.

---

### Q10: How should KeyboardController be designed?
Defined as a protocol:
```swift
public protocol KeyboardControllerProtocol: Sendable {
    func typeText(_ text: String) async -> Bool
    func postShortcut(key: CGKeyCode, modifiers: CGEventFlags) async -> Bool
}
```
Uses `CGEventCreateKeyboardEvent` for posting synthetic keystrokes into active UI controls. Gated by `ActionPolicy`.

---

### Q11: How should VisualVerifier determine success?
1. **Accessibility Verification:** Query target element state post-action (e.g., verifying `AXUIElement` state changed, dialog closed, or active window updated).
2. **Visual Verification:** If AX verification is unavailable, capture an in-memory frame 150ms post-action and verify OCR text changed or target element disappeared.
3. Returns `VerificationResult`: `.verified`, `.failed(reason: String)`, `.uncertain`.

---

### Q12: How should retries work?
* Maximum 1 retry attempt per action.
* If AX primary press fails -> Retry via Vision OCR + `CursorController`.
* If Vision OCR click fails -> Return `.failed`, pass error to `ResponseComposer`. No infinite loops.

---

### Q13: How should destructive visual actions be handled?
Any visual request targeting high-risk keywords or UI labels (e.g., "Click Delete All", "Click Format Drive", "Click Confirm Payment") is passed through `ActionPolicy.evaluate`.
`ActionPolicy` returns `.confirm(prompt: ...)` -> `TaskManager` enters `.waitingForConfirmation`, requesting explicit user approval ("Yes") before `VisualActionExecutor` fires the click.

---

### Q14: How should ActionPolicy interact with visual actions?
`ActionPolicy.evaluate` receives `ActionProposal.visualAction(target: String, actionType: VisualActionType)`. It evaluates the target string and action type against safety rules (credentials, financial, destructive file operations, system settings) before any mouse event or AX press occurs.

---

### Q15: How should Hermes coexist with native visual execution?
* **Hermes**: Complex multi-step web research, file organization, API orchestration, and browser-based agentic tasks (`browser` toolset).
* **Native Visual Execution**: Desktop macOS app interactions (System Settings, Mail, Finder, local native utilities) requiring direct AX press or coordinate clicks.
* OmniRouter routes web/browser tasks to `.agenticTask` (Hermes) and native OS/desktop UI tasks to `.visualAction` (Native Visual Execution).

---

### Q16: What should be implemented in Phase III-A vs III-B vs III-C?
* **Phase III-A (Core Primitives)**: `AccessibilityProvider` (targeted AX search & press), `CursorController`, `KeyboardController`, `CoordinateTransformer`.
* **Phase III-B (Visual Orchestration & Gating)**: `VisualActionExecutor` (AX primary -> Vision OCR fallback), `ActionPolicy` visual risk evaluation, `ConversationController` integration.
* **Phase III-C (Verification & Retries)**: `VisualVerifier` (post-action state verification & single retry loop).

---

### Q17: What should NOT be implemented yet?
* Multimodal vision models (LLaVA/Gemini vision).
* Continuous screen streaming (`SCStream`).
* Full AX tree narration into conversational context.
* Indefinite agentic retry loops.

---

### Q18: What are the biggest architectural risks?
1. **TCC Permissions**: Accessibility (`AXIsProcessTrusted`) and Screen Recording permissions denied by user. (Mitigated by clear permission status reporting).
2. **Unresponsive AX Apps**: Hanging `AXUIElement` calls if target app is frozen. (Mitigated by 500ms timeout boundary).
3. **Coordinate Drift**: Retina scaling / display origin offsets on multi-monitor setups. (Mitigated by strict `CoordinateTransformer` unit tests).

---

### Q19: What abstractions should be stable before coding begins?
* `TargetCandidate`
* `AccessibilityProviderProtocol`
* `VisionProviderProtocol`
* `CursorControllerProtocol`
* `KeyboardControllerProtocol`
* `CoordinateTransformerProtocol`
* `VisualActionExecutorProtocol`
* `VisualVerifierProtocol`

---

### Q20: What tests should exist before integration with ConversationController?
* `TargetCandidate` creation & AX attribute mapping tests.
* `CoordinateTransformer` point math & Retina scaling unit tests.
* `AccessibilityProvider` targeted search & press mock tests.
* `VisualActionExecutor` AX-primary / Vision-fallback decision matrix unit tests.
* `ActionPolicy` visual safety gate unit tests.

---

## 2. IMPLEMENTATION-READY PHASE III ARCHITECTURAL BLUEPRINT

### Component Boundaries & Protocols

```swift
// MARK: - 1. Target Candidate & Types

public enum VisualActionKind: String, Codable, Sendable {
    case click
    case doubleClick
    case rightClick
    case typeText
}

public struct TargetCandidate: Equatable, Sendable {
    public let id: UUID
    public let role: String
    public let title: String
    public let bounds: CGRect
    public let confidence: Float
    public let appBundleID: String?
    public let pid: pid_t?

    public init(
        id: UUID = UUID(),
        role: String,
        title: String,
        bounds: CGRect,
        confidence: Float = 1.0,
        appBundleID: String? = nil,
        pid: pid_t? = nil
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.bounds = bounds
        self.confidence = confidence
        self.appBundleID = appBundleID
        self.pid = pid
    }
}

public enum VerificationResult: Equatable, Sendable {
    case verified
    case failed(reason: String)
    case uncertain
}

// MARK: - 2. Abstraction Protocols

public protocol AccessibilityProviderProtocol: Sendable {
    func findTarget(label: String, role: String?, appBundleID: String?) async -> TargetCandidate?
    func performPress(candidate: TargetCandidate) async -> Bool
    func isPermissionGranted() -> Bool
}

public protocol CursorControllerProtocol: Sendable {
    func click(at point: CGPoint) async -> Bool
    func doubleClick(at point: CGPoint) async -> Bool
    func rightClick(at point: CGPoint) async -> Bool
}

public protocol KeyboardControllerProtocol: Sendable {
    func typeText(_ text: String) async -> Bool
}

public protocol CoordinateTransformerProtocol: Sendable {
    func visionBoundsToQuartzPoint(visionBounds: CGRect, displayBounds: CGRect) -> CGPoint
}

public protocol VisualVerifierProtocol: Sendable {
    func verifyActionSuccess(target: TargetCandidate, actionKind: VisualActionKind) async -> VerificationResult
}

public protocol VisualActionExecutorProtocol: Sendable {
    func executeVisualAction(
        targetLabel: String,
        actionKind: VisualActionKind,
        textToType: String?
    ) async -> (success: Bool, resultText: String)
}
```

---

### Data Flow & Execution Sequence

```
                                USER (Voice / Text)
                                         │
                                         ▼
                               ConversationController
                                         │
                               OmniRouteGateway.resolve
                                         │
                     (ActionProposal.visualAction / .systemCapability)
                                         │
                                         ▼
                               ActionPolicy.evaluate
                               (ALLOW / CONFIRM / DENY)
                                         │
                                         ▼
                             VisualActionExecutor
                                         │
             ┌───────────────────────────┴───────────────────────────┐
             │ (Step 1: AX Primary <5ms)                             │ (Step 2: Vision Fallback)
             ▼                                                       ▼
    AccessibilityProvider                                  ScreenCaptureProvider (In-Memory)
  (Targeted AX search & press)                                       │
             │                                                       ▼
             │                                                VisionProvider (VNRecognizeText OCR)
             │                                                       │
             │                                                       ▼
             │                                             CoordinateTransformer
             │                                       (Vision bounds → Quartz points)
             │                                                       │
             │                                                       ▼
             │                                              CursorController / Keyboard
             │                                             (CGEvent click/type simulation)
             │                                                       │
             └───────────────────────────┬───────────────────────────┘
                                         │
                                         ▼
                                  VisualVerifier
                             (Post-action state check)
                                         │
                                         ▼
                                 ResponseComposer
                           (displayText vs spokenText)
                                         │
                                         ▼
                                  Display + Speech
```

---

### Implementation Phasing & Order

1. **Phase III-A (Core Primitives & Abstractions)**:
   * Build `AccessibilityProvider` (Targeted AX search & `kAXPressAction`).
   * Build `CursorController` (`CGEvent` mouse click/move).
   * Build `KeyboardController` (`CGEvent` text typing).
   * Build `CoordinateTransformer` (Vision normalized bounds → Quartz point math).
2. **Phase III-B (Visual Orchestration & Safety Integration)**:
   * Build `VisualActionExecutor` (AX primary -> Vision OCR fallback).
   * Extend `ActionPolicy` for visual action safety gating.
   * Wire `VisualActionExecutor` into `ConversationController.swift`.
3. **Phase III-C (Verification & Retries)**:
   * Build `VisualVerifier` (Post-action UI state verification & single retry loop).
   * Build comprehensive `PhaseIIITests.swift` suite.
