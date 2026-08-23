# ROGER — PHASE III PRE-IMPLEMENTATION FORENSIC AUDIT REPORT
**Target System:** Visual Action, UI Automation, & Closed-Loop Execution Layer  
**Audit Baseline:** Post-Phase-II-B Hardened & Verified State  
**Audit Date:** Thu Aug 20 2026  

---

## 1. EXECUTIONS AUDIT (CURRENT MECHANISMS 1–14)

1. **Application Launching:**  
   `DirectActionEngine.launchApp(named:)` (`Core/Execution/DirectActionEngine.swift:64`) uses `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` or `/usr/bin/open -a <name>`.
2. **Application Targeting:**  
   Targeted by app name string passed to `DirectActionEngine.execute(kind: .launchApplication, target: appName)`. No `NSRunningApplication` PID tracking or window handle targeting.
3. **Accessibility Actions:**  
   **Zero implementation in codebase.** No `AXUIElement` calls exist.
4. **Mouse Movement:**  
   **Zero implementation in codebase.** No `CGEvent` mouse move calls exist.
5. **Coordinate Clicking:**  
   **Zero implementation in codebase.** No `CGEvent` mouse click or coordinate translation exists.
6. **Keyboard Input:**  
   **Zero implementation in codebase.** No `CGEvent` key events or AppleScript keystrokes exist.
7. **Screenshot Capture:**  
   * **Disk PNG helper:** `DirectActionEngine.captureScreenshot()` (`Core/Execution/DirectActionEngine.swift:122`) uses `/usr/sbin/screencapture` writing to `~/Desktop`.
   * **Visual query helper:** `ConversationController.captureScreenExcludingRoger()` (`Core/Conversation/ConversationController.swift:921`) uses `ScreenCaptureKit` (`SCScreenshotManager.captureImage`) in-memory with `SCContentFilter` excluding Roger's PID windows.
8. **Visual/OCR Perception:**  
   `ConversationController.executeVisualScreenAnalysis` (`Core/Conversation/ConversationController.swift:894`) uses `VNRecognizeTextRequest` on the in-memory `CGImage` captured by `ScreenCaptureKit`. Returns text summary (*"On your screen, I can read: ..."*).
9. **Hermes Task Execution:**  
   `TaskManager.startTask(request:goal)` spawns `HermesService.streamRequest`, which launches `/usr/local/bin/hermes chat -q <query> --quiet --source roger` (`Hermes/HermesCLITransport.swift:51`).
10. **TaskManager Orchestration:**  
    `TaskManager` (`Core/Tasks/TaskManager.swift`) tracks session state (`TaskSession`), manages active task state machine (`.working`, `.waitingForClarification`, `.waitingForConfirmation`, `.completed`, etc.), and streams `HermesTransportEvent` via `onEvent`.
11. **ActionPolicy Authorization:**  
    `ActionPolicy.evaluate(proposal:context:)` (`Core/Conversation/ActionPolicy.swift:69`) classifies proposals into `.allow`, `.confirm`, or `.deny` based on hardcoded risk rules (credentials, financial, destructive file operations, system modifications, safe reads, application launch).
12. **Action Result Reporting:**  
    * Direct actions: `DirectActionResult(success:resultText:kind:)` → `ResponseComposer.compose(input: .taskCompleted(resultText:...))` → `ConversationResponse`.
    * Visual queries: `executeVisualScreenAnalysis` → `ResponseComposer.compose(input: .taskCompleted(resultText:...))` → `ConversationResponse`.
    * Hermes tasks: `HermesTransportEvent` → `TaskManager.onEvent` → `ResponseComposer.compose(input: .taskCompleted(resultText:...))` → `PanelContentView` UI display & TTS.
13. **Action Failure Handling:**  
    * Direct actions: `DirectActionResult(success: false, resultText: ...)` → `ResponseComposer.compose(input: .taskFailed(errorText:...))` → returns user-safe error message, 0 Hermes tasks spawned.
    * ScreenCaptureKit failures: caught in `executeVisualScreenAnalysis`, prints `[Perception]` log, returns `"I couldn't capture your screen, sir. Please verify Screen Recording permissions."`.
    * Hermes task failures: `InteractionClassifier` inspects output; if permission error -> `.waitingForPermission`, else `.failed` -> `ResponseComposer.compose(input: .taskFailed(errorText:...))`.
14. **Existing Verification After Actions:**  
    * Direct actions: Return status of process termination / `NSWorkspace.openApplication` completion handler boolean (`DirectActionResult.success`). Zero post-action screen diffing or state verification.
    * Hermes tasks: Process exit code check (`exitCode == 0`).
    * Visual queries: Read-only; no state change to verify.

---

## 2. EXECUTION PATH TRACES (PATHS A–E)

### Path A: "Open Safari"
- **Entry point**: `PanelContentView` → `ConversationController.handleUserInput("Open Safari")`
- **Router**: `ConversationalEngine.resolveTurn` → `DefaultOmniRouteGateway.resolve` → returns `ConversationDecision(intent: .systemCapabilityCall, proposedAction: .systemCapability(capabilityID: .launchApplication, arguments: ["appName": "Safari"]))`.
- **Policy**: `ActionPolicy.evaluate(proposal: .systemCapability(capabilityID: .launchApplication, arguments: ...))` → returns `.allow(reason: .safeApplicationLaunch)`.
- **TaskManager**: Not involved (`taskManager.activeSnapshot == nil`).
- **Hermes**: Not involved (0 Hermes processes spawned).
- **DirectActionEngine**: `ConversationController.handleDirectSystemCapability` calls `DirectActionEngine.execute(kind: .launchApplication, target: "Safari")` → uses `NSWorkspace.shared.urlForApplication` or `/usr/bin/open -a Safari`.
- **Accessibility layer**: Not involved.
- **Perception layer**: Not involved.
- **Mouse/keyboard**: Not involved.
- **Result propagation**: `DirectActionResult(success: true, resultText: "Opened Safari", kind: .launchApplication)`.
- **Verification**: `NSWorkspace` / `Process` termination status (`success: true`).
- **ResponseComposer**: `ResponseComposer.compose(input: .taskCompleted(resultText: "Opened Safari"))` → `spokenText: "Done, sir. Opened Safari"`, `displayText: "Done, sir. Opened Safari"`.
- **UI response**: Displayed in `PanelContentView` and spoken via `SpeechOutputService` (Kokoro TTS). `RoutingTrace(route: .directAction, executor: .directTool)`.

### Path B: "Click the Shop button"
- **Entry point**: `PanelContentView` → `ConversationController.handleUserInput("Click the Shop button")`
- **Router**: `OmniRouteGateway.resolve` → returns `ConversationDecision(intent: .executionTaskProposal, proposedAction: .visualInspection(prompt: "Click the Shop button"))` (or `.taskExecution`).
- **Policy**: `ActionPolicy.evaluate(proposal: .visualInspection(...))` → returns `.allow(reason: .safeQuery)`.
- **TaskManager**: Not involved for visual inspection routing.
- **Hermes**: Not involved.
- **DirectActionEngine**: Not involved.
- **Accessibility layer**: **MISSING.** Currently, `ConversationController.handleVisualInspection` executes `executeVisualScreenAnalysis` which performs ScreenCaptureKit + Vision OCR, returning text read on screen. There is NO `AXUIElement` or `CGEvent` mouse click handler connected to click UI elements!
- **Perception layer**: ScreenCaptureKit (`captureScreenExcludingRoger`) + Apple Vision OCR (`VNRecognizeTextRequest`). Reads text on screen, but cannot translate button text into click actions.
- **Mouse/keyboard**: **MISSING.** Zero `CGEvent` mouse click code exists in the codebase.
- **Result propagation**: OCR text output is formatted as `"On your screen, I can read: ..."` or visual placeholder.
- **Verification**: None.
- **ResponseComposer**: Formats display text and spoken text.
- **UI response**: Displayed and spoken. `RoutingTrace(route: .visualAction, executor: .perception)`.

### Path C: "Type hello"
- **Entry point**: `PanelContentView` → `ConversationController.handleUserInput("Type hello")`
- **Router**: `OmniRouteGateway.resolve` → returns `ConversationDecision(intent: .executionTaskProposal, proposedAction: .taskExecution(goal: "Type hello"))`.
- **Policy**: `ActionPolicy.evaluate` → returns `.allow(reason: .standardTaskExecution)`.
- **TaskManager**: `TaskManager.startTask(request: "Type hello")` starts task session.
- **Hermes**: `HermesService.streamRequest("Type hello")` spawns `hermes chat -q "Type hello"`.
- **DirectActionEngine**: Not involved.
- **Accessibility layer**: Not involved.
- **Perception layer**: Not involved.
- **Mouse/keyboard**: **MISSING.** Neither Hermes CLI nor Roger Core has a native keyboard event simulator (`CGEventCreateKeyboardEvent`) connected to type text into active applications.
- **Result propagation**: Hermes text response stream via `TaskManager.onEvent`.
- **Verification**: Hermes exit code.
- **ResponseComposer**: Formats Hermes final result.
- **UI response**: Displayed and spoken. `RoutingTrace(route: .agenticTask, executor: .hermes)`.

### Path D: "Open Chrome and click a button"
- **Entry point**: `PanelContentView` → `ConversationController.handleUserInput("Open Chrome and click a button")`
- **Router**: `OmniRouteGateway.resolve` → classifies as compound request, returns `intent: .executionTaskProposal`, `proposedAction: .taskExecution(goal: "Open Chrome and click a button")`.
- **Policy**: `ActionPolicy.evaluate(proposal: .taskExecution(...))` → `.allow(reason: .standardTaskExecution)`.
- **TaskManager**: `TaskManager.startTask` launched.
- **Hermes**: Launched (`hermes chat -q "Open Chrome and click a button"`). Hermes can launch Chrome via bash `open -a Google Chrome`, but cannot interact visually or perform mouse clicks without native OS action primitives.
- **DirectActionEngine**: Not invoked directly because OmniRoute routed the entire multi-step goal to Hermes.
- **Accessibility / Perception / Mouse**: Missing for UI interaction steps.
- **Result propagation**: Hermes CLI output stream.
- **Verification**: Process exit code.
- **ResponseComposer**: Sanitizes and formats response.
- **UI response**: Displayed and spoken. `RoutingTrace(route: .agenticTask, executor: .hermes)`.

### Path E: Multi-Step Task ("Organize Downloads folder")
- **Entry point**: `PanelContentView` → `ConversationController.handleUserInput("Organize my Downloads folder")`
- **Router**: `OmniRouteGateway.resolve` → `intent: .executionTaskProposal`, `proposedAction: .taskExecution(goal: "Organize my Downloads folder")`.
- **Policy**: `ActionPolicy.evaluate` → `.allow(reason: .standardTaskExecution)`.
- **TaskManager**: `TaskManager.startTask` creates `TaskSession` with state `.working`.
- **Hermes**: `HermesService.streamRequest` runs `hermes chat -q "Organize my Downloads folder"`. Hermes executes file system operations (moving files, creating directories) via its internal bash tools.
- **DirectActionEngine**: Not involved (Hermes handles CLI/file tasks directly).
- **Accessibility / Perception / Mouse**: Not involved.
- **Result propagation**: Hermes streams stderr (`session_id`) and stdout (activity/results) → `TaskManager.handleTransportEvent` → `InteractionClassifier.classify` checks for warnings/clarifications → `onEvent` notifies `PanelContentView`.
- **Verification**: Hermes exit code 0 + stdout text.
- **ResponseComposer**: `ResponseComposer.compose(input: .taskCompleted(resultText:...))` formats display text and spoken summary.
- **UI response**: `RogerResponseView` displays full report; TTS speaks condensed summary. `RoutingTrace(route: .agenticTask, executor: .hermes)`.

---

## 3. ANSWERS TO 14 ARCHITECTURAL AUDIT QUESTIONS

1. **What already works?**
   - Centralized OmniRouter decision gateway (`DefaultOmniRouteGateway`).
   - Deterministic direct macOS system actions (`DirectActionEngine`).
   - Agentic multi-step CLI/file tasks (`TaskManager` + `HermesService`).
   - Hardened pre-execution safety gating (`ActionPolicy`).
   - In-memory screen capture with Roger window exclusion (`ScreenCaptureKit`).
   - On-device text recognition (`Vision` framework).
   - Unified privacy sanitization & display/spoken response composition (`ResponseComposer`).
   - Developer routing observability (`RoutingTrace`).
   - Local neural TTS (`KokoroSpeechProvider`) with `AppleSpeechProvider` fallback.

2. **What is duplicated?**
   - `IntentRouter.swift`: Legacy static regex/keyword classifier (`cancelTask`, `statusQuery`, `continueTask`, `startTask`), duplicated by `ConversationalEngine.resolveTurnFastPath`.
   - Capability IDs: `SystemCapabilityID` in `OmniRouteGateway.swift` vs `DirectActionKind` in `DirectActionEngine.swift` (mapped cleanly via `extractTargetAndKind`).

3. **What is missing?**
   - **Native Accessibility Action Provider (`AXUIElement`)**: No code to inspect UI element roles (`AXButton`, `AXTextField`), titles, bounds, or perform press/click actions natively.
   - **Cursor & Mouse Controller (`CGEvent`)**: No code to move mouse pointer (`CGEventCreateMouseEvent`), post mouse clicks, double clicks, or drag events.
   - **Keyboard Simulator (`CGEvent`)**: No code to post synthetic keystrokes into active applications.
   - **Visual Action Executor**: No component to bridge OCR text observations / element bounds to physical click or type actions.
   - **Closed-Loop Visual Verifier**: No mechanism to verify post-action state changes (e.g. confirming a button was pressed or a dialog appeared).

4. **Where visual actions currently live?**
   - `Core/Conversation/OmniRouteGateway.swift`: `ActionProposal.visualInspection(prompt:)`.
   - `Core/Conversation/RoutingTrace.swift`: `RoutingCategory.visualAction`, `RoutingExecutor.perception`.
   - `Core/Conversation/ConversationController.swift`: `handleVisualInspection(prompt:rawUserInput:genID:)` and `executeVisualScreenAnalysis(prompt:)`.

5. **Whether coordinate clicking is deterministic or heuristic?**
   - Neither. Coordinate clicking is **currently non-existent** in the codebase. Zero mouse event code exists.

6. **Whether Roger verifies that an action actually succeeded?**
   - Direct actions: Checks process termination status (`exitCode == 0`) or AppKit workspace completion boolean (`DirectActionResult.success`). Zero visual/UI state verification.
   - Hermes tasks: Checks process termination status (`exitCode == 0`).
   - Visual queries: Read-only; no state change to verify.

7. **Whether an action can be retried safely?**
   - Currently, task resumption (`taskManager.resumeActiveTask`) can resend input to an existing Hermes session. Direct actions do not have an automated retry loop if execution returns `success: false`.

8. **Whether actions are idempotent?**
   - App launching (`launchApplication`) and screen locking (`lockScreen`) are idempotent.
   - Destructive file actions and synthetic mouse/keyboard inputs are non-idempotent and require explicit `ActionPolicy` safety confirmation before dispatch.

9. **How active application/window targeting works?**
   - `NSWorkspace.shared.openApplication` targets applications by bundle identifier or app name.
   - `ScreenCaptureKit` queries active windows via `SCShareableContent` and targets the main display matching `CGMainDisplayID()`.
   - Active frontmost window targeting (`NSWorkspace.shared.frontmostApplication`) is not yet exposed as an execution target parameter.

10. **Whether multi-monitor coordinates are handled correctly?**
    - `ScreenCaptureKit` captures the main display (`CGMainDisplayID()`).
    - Coordinate translation across multiple displays (`NSScreen.screens` vs Quartz global display space) is not yet implemented because mouse event simulation does not exist.

11. **Whether Retina scaling is handled correctly?**
    - `ScreenCaptureKit` uses `.bestResolution` for `SCStreamConfiguration`, matching native pixel dimensions.
    - Bounding box conversion between normalized Vision coordinates (`0.0...1.0` with origin bottom-left) and Quartz screen points (`Points` with origin top-left) is not yet implemented.

12. **Whether Accessibility and visual perception can coexist cleanly?**
    - **YES.** As established in Phase II-B:
      * **Accessibility (`AXUIElement`)** provides fast (<5ms), exact, non-heuristic UI element bounds, titles, and native press actions (`kAXPressAction`) without screen capture latency or coordinate math.
      * **Visual Perception (`ScreenCaptureKit` + `Vision` OCR)** provides fallback visual understanding when accessibility nodes are missing (web canvases, custom graphics).
      * Both sit under `PerceptionCoordinator` without conflicting.

13. **Whether Hermes currently owns too much responsibility?**
    - Yes, for simple OS actions. When OmniRoute routes a request like "Open Chrome and click a button" to Hermes, Hermes tries to run CLI bash commands, but lacks native OS cursor/UI control. Simple direct actions belong in `DirectActionEngine` / `VisualActionExecutor`, leaving Hermes focused on complex, multi-step agentic planning.

14. **Whether any Phase III implementation would duplicate existing functionality?**
    - No, provided Phase III builds on the existing `DirectActionEngine` / `ActionPolicy` / `ResponseComposer` architecture rather than creating parallel execution engines or competing routers.

---

## 4. PHASE III CURRENT STATE & ROADMAP

### Existing Capabilities
* Centralized OmniRouter decision gateway (`DefaultOmniRouteGateway`).
* Deterministic direct macOS system actions (`DirectActionEngine`).
* Agentic multi-step CLI/file tasks (`TaskManager` + `HermesService`).
* Authoritative safety gating (`ActionPolicy`).
* In-memory screen capture with Roger window exclusion (`ScreenCaptureKit`).
* On-device OCR text recognition (`Vision` framework).
* Unified privacy sanitization & display/spoken response composition (`ResponseComposer`).
* Developer routing observability (`RoutingTrace`).

### Missing Capabilities for Phase III
1. **Native Accessibility Action Provider (`AccessibilityProvider`)**: `AXUIElement` tree reader and native press action executor.
2. **Cursor & Mouse Controller (`CursorController`)**: `CGEvent` mouse positioning, click, double-click, and drag simulator.
3. **Synthetic Keyboard Simulator (`KeyboardController`)**: `CGEvent` key stroke simulator for text entry into active controls.
4. **Coordinate & Bounds Transformer (`CoordinateTransformer`)**: Normalized Vision OCR / AX bounds to Quartz screen coordinate converter (handling Retina scaling & display origins).
5. **Closed-Loop Visual Verifier (`VisualVerifier`)**: Post-action state verifier (confirming UI element state changes after action).

### Architectural Conflicts to Avoid
* **Do NOT bypass `ActionPolicy`**: All visual/cursor actions targeting UI elements must be gated by `ActionPolicy` prior to execution.
* **Do NOT bypass `ResponseComposer`**: All visual action results must be formatted into `RogerResponse` via `ResponseComposer`.
* **Do NOT introduce persistent screen streams**: Single-frame capture (`SCScreenshotManager.captureImage`) remains the standard.
* **Do NOT duplicate routers or task managers**: `ConversationController` and `TaskManager` maintain sole ownership of routing and session lifecycle.

### Recommended Phase III Component Boundaries

```
                         USER (Voice / Text)
                                 │
                                 ▼
                       ConversationController
                                 │
                       OmniRouteGateway.resolve
                                 │
                     (ActionProposal.visualAction)
                                 │
                                 ▼
                       ActionPolicy.evaluate
                       (ALLOW / CONFIRM / DENY)
                                 │
                                 ▼
                     PerceptionCoordinator
                                 │
             ┌───────────────────┴───────────────────┐
             │ (Primary: AXUIElement)                │ (Fallback: ScreenCaptureKit + Vision)
             ▼                                       ▼
    AccessibilityProvider                  ScreenCaptureProvider (In-Memory)
    (AXUIElement bounds/press)                       │
             │                                       ▼
             │                                VisionProvider (VNRecognizeText OCR)
             │                                       │
             └───────────────────┬───────────────────┘
                                 │
                                 ▼
                       CoordinateTransformer
                 (Vision/AX bounds → Quartz points)
                                 │
                                 ▼
                       VisualActionExecutor
                (AX Press / CGEvent Mouse/Keyboard)
                                 │
                                 ▼
                          VisualVerifier
                     (Post-action UI state check)
                                 │
                                 ▼
                          ResponseComposer
                    (displayText vs spokenText)
                                 │
                                 ▼
                           Display + Speech
```

### Exact Files Likely to Change (in Phase III Implementation)
* `Core/Execution/AccessibilityProvider.swift` (New file: AXUIElement tree inspection & native actions)
* `Core/Execution/CursorController.swift` (New file: CGEvent mouse movement & click simulation)
* `Core/Execution/KeyboardController.swift` (New file: CGEvent keyboard text typing simulator)
* `Core/Execution/CoordinateTransformer.swift` (New file: Coordinate space & Retina scaling transformer)
* `Core/Execution/VisualActionExecutor.swift` (New file: Visual action orchestrator)
* `Core/Conversation/ConversationController.swift` (Wire `VisualActionExecutor` for visual action turns)
* `Core/Conversation/ActionPolicy.swift` (Extend safety gating for visual actions targeting destructive UI elements)
* `Package.swift` (Register Phase III test targets)

### Files That MUST Remain Untouched
* `Core/Conversation/ResponseComposer.swift` (Hardened tone, Markdown formatting, path sanitization)
* `Services/KokoroSpeechProvider.swift` (Hardened binary IPC & Python worker manager)
* `Services/SpeechOutputService.swift` (Hardened Kokoro + Apple TTS fallback orchestrator)
* `Core/Tasks/TaskManager.swift` (Hardened task session state machine & lifecycle)
* `Hermes/HermesCLITransport.swift` (Hardened async CLI process handler)
* `Tests/ForensicSafetyRegressionTests.swift` (Phase-I safety regression suite)
* `Tests/PhaseIIATests.swift` (Phase-II-A direct routing & observability suite)
* `Tests/PhaseIIBTests.swift` (Phase-II-B perception suite)

### Recommended Implementation Order
1. **Step 1: Native Accessibility Provider (`AccessibilityProvider`)**: Implement `AXUIElement` inspection and native press actions (`kAXPressAction`).
2. **Step 2: Cursor & Keyboard Controllers (`CursorController` / `KeyboardController`)**: Implement `CGEvent` mouse click/move and keyboard typing simulators.
3. **Step 3: Coordinate & Retina Transformer (`CoordinateTransformer`)**: Build Quartz point conversion for normalized Vision bounds and AppKit Cocoa frames.
4. **Step 4: Visual Action Executor (`VisualActionExecutor`)**: Combine Accessibility fast path + Vision OCR fallback to execute target clicks/types.
5. **Step 5: ActionPolicy Integration**: Enforce safety gating on visual targets before dispatch.
6. **Step 6: ConversationController Wiring & Verification**: Connect `VisualActionExecutor` inside `ConversationController`, routing all outcomes through `ResponseComposer`.
7. **Step 7: Phase III Test Suite**: Build `PhaseIIITests.swift` validating accessibility button clicks, text typing, safety intercepts, and zero regressions.

### Phase III Test Strategy
* **Mock Unit Tests (Deterministic)**: Test `VisualActionExecutor` and `CoordinateTransformer` using mock UI element bounds and OCR observations without requiring live OS interaction.
* **Interactive Test Target (`RogerPhaseIIITests`)**: Executable target prompting user to grant Accessibility permissions (`AXIsProcessTrusted`), verifying window enumeration, element targeting, and safe click execution.
