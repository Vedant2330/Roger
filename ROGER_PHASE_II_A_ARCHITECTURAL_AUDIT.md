# ROGER — PHASE II-A ARCHITECTURAL AUDIT REPORT
**Target System:** Conversational Routing & Native macOS Execution Layer  
**Audit Baseline:** Post-Phase-I Hardened State  
**Audit Date:** Wed Aug 19 2026  

---

## 1. EXECUTIVE SUMMARY

An exhaustive, non-mutating architectural audit of the Roger codebase was conducted to determine whether **OmniRouter** is currently the central traffic controller for conversational requests, direct tool execution, agentic tasks, perception, and safety gates.

### Key Finding
The current architecture is **B — PARTIALLY CENTRALIZED / CONTROLLED REFACTOR**.

* **What is already centralized:** `ConversationController` (`Core/Conversation/ConversationController.swift:6`) routes all incoming user text turns through `ConversationalEngine` (`Core/Conversation/ConversationalEngine.swift:6`) to `DefaultOmniRouteGateway` (`Core/Conversation/OmniRouteGateway.swift:203`). All generated execution outputs converge strictly on `ResponseComposer` (`Core/Conversation/ResponseComposer.swift:33`) for privacy sanitization and formatting before display and synthesis via `SpeechOutputService` (`Services/SpeechOutputService.swift:6`) and `KokoroSpeechProvider` (`Services/KokoroSpeechProvider.swift:6`).
* **What is missing / bypassed:**
  1. **Direct Actions Bypassed:** `DirectActionEngine` (`Core/Execution/DirectActionEngine.swift:27`) exists for local macOS commands (`launchApplication`, `openURL`, `setVolumeLevel`, `lockScreen`, `captureScreen`), but is **completely disconnected** from `ConversationController` (which returns a hardcoded placeholder: *"Direct computer action will be available soon, sir."*).
  2. **Perception Unimplemented:** Visual query turns return a static placeholder without invoking screen capture or vision models.
  3. **Routing Observability Unbound:** Unified types (`RoutingCategory`, `RoutingExecutor`, `RoutingTrace`) already exist in `Core/Conversation/RoutingTrace.swift`, but are not yet emitted by `OmniRouteGateway` or logged during turn resolution.
  4. **Duplicate Classifiers Present:** `IntentRouter` (`Core/Conversation/IntentRouter.swift:4`) remains as a legacy duplicate static classifier alongside `ConversationalEngine.resolveTurnFastPath` and `DefaultOmniRouteGateway`.

---

## 2. CURRENT REQUEST LIFECYCLE

```
[User Input: Voice / Text]
         ↓
  SpeechManager / PanelContentView (UI/Views/PanelContentView.swift:525)
         ↓
  ConversationController.handleUserInput(_:generationID:) (Core/Conversation/ConversationController.swift:34)
         ↓
  ContextManager.recordUserTurn(_:generationID:) & getSnapshot() (Core/Conversation/ContextManager.swift)
         ↓
  ConversationalEngine.resolveTurn(input:activeSnapshot:contextSnapshot:gateway:) (Core/Conversation/ConversationalEngine.swift:78)
         │
         ├──→ [Fast Path Check (<1ms)] (ConversationalEngine.swift:15)
         │       └─ Stop / Cancel / Pending Interaction / Status Query
         │
         └──→ [Semantic Gateway Check]
                 └─ OmniRouteGateway.resolve(_:) (Core/Conversation/OmniRouteGateway.swift:197)
                         ↓
                 ConversationDecision (SystemIntentCategory + ActionProposal)
         ↓
  ConversationController.handleOmniRouteDecision(_:rawUserInput:generationID:) (Core/Conversation/ConversationController.swift:410)
         │
         ├── Dialogue/Knowledge → Return immediate conversational response
         └── ExecutionTaskProposal → ActionPolicy.evaluate(proposal:context:) (Core/Conversation/ActionPolicy.swift:69)
                 │
                 ├── .allow   → TaskManager.startTask(request:generationID:) (Core/Tasks/TaskManager.swift:29)
                 ├── .confirm → TaskManager.requestConfirmation(request:prompt:generationID:) (Core/Tasks/TaskManager.swift:70)
                 └── .deny    → Return safety denial response
                         ↓
                 HermesService.streamRequest(_:taskID:) (Hermes/HermesService.swift:57)
                         ↓
                 HermesCLITransport process stdout/stderr (Hermes/HermesCLITransport.swift:37)
                         ↓
                 InteractionClassifier.classify(_:) (Core/Conversation/InteractionClassifier.swift:13)
                         ↓
                 TaskManager.onEvent closure (Core/Tasks/TaskManager.swift:189)
         ↓
  ResponseComposer.compose(input:generationID:) (Core/Conversation/ResponseComposer.swift:37)
         ↓
  RogerResponse (spokenText, displayText, responseType, followUpContext, generationID)
         ↓
  PanelContentView UI Display + SpeechOutputService.speak(_:) (Services/SpeechOutputService.swift:24)
         ↓
  KokoroSpeechProvider IPC Binary Worker (Services/KokoroSpeechProvider.swift:23)
```

### Request Stage Details

| Stage | File | Type | Method | Responsibility | Caller | Callee |
|---|---|---|---|---|---|---|
| 1. Input Capture | `UI/Views/PanelContentView.swift` | `PanelContentView` | `processQuery(_:)` | Captures voice transcript or text input | UI Layer | `ConversationController` |
| 2. History Recording | `Core/Conversation/ContextManager.swift` | `ContextManager` | `recordUserTurn(_:generationID:)` | Appends turn to bounded ring buffer | `ConversationController` | Self |
| 3. Turn Resolution | `Core/Conversation/ConversationalEngine.swift` | `ConversationalEngine` | `resolveTurn(...)` | Checks fast path safety, then calls OmniRoute | `ConversationController` | `OmniRouteGateway` |
| 4. Semantic Decision | `Core/Conversation/OmniRouteGateway.swift` | `DefaultOmniRouteGateway` | `resolve(_:)` | Queries local LLM (`http://localhost:20128/v1`) | `ConversationalEngine` | URLSession HTTP POST |
| 5. Policy Gate | `Core/Conversation/ActionPolicy.swift` | `ActionPolicy` | `evaluate(proposal:context:)` | Classifies risk (ALLOW / CONFIRM / DENY) | `ConversationController` | Self |
| 6. Execution Dispatch | `Core/Tasks/TaskManager.swift` | `TaskManager` | `startTask(request:generationID:)` | Spawns background task session & transport | `ConversationController` | `HermesService` |
| 7. Transport Stream | `Hermes/HermesCLITransport.swift` | `HermesCLITransport` | `streamRequest(...)` | Spawns `hermes chat -q` process | `HermesService` | Process stdin/stdout |
| 8. Output Classification | `Core/Conversation/InteractionClassifier.swift` | `InteractionClassifier` | `classify(_:)` | Inspects output for timeouts/clarifications | `TaskManager` | Self |
| 9. Response Composition | `Core/Conversation/ResponseComposer.swift` | `ResponseComposer` | `compose(input:generationID:)` | Tone formatting & path sanitization | `ConversationController` / `PanelContentView` | Self |
| 10. Output Synthesis | `Services/SpeechOutputService.swift` | `SpeechOutputService` | `speak(_:onFinish:)` | Orchestrates Kokoro TTS with Apple fallback | `PanelContentView` | `KokoroSpeechProvider` |

---

## 3. CURRENT OMNIROUTER ANALYSIS

* **Location:** Protocol and implementation defined in `Core/Conversation/OmniRouteGateway.swift:197`.
* **Public API:** `func resolve(_ request: ConversationRequest) async throws -> ConversationDecision`
* **Inputs:** `ConversationRequest` containing `conversationID`, `generationID`, `userInput`, `dialogHistory`, `activeTaskSummary`, `pendingInteractionState`, `availableCapabilities`, `availableReferents`, `policyConstraints`.
* **Outputs:** `ConversationDecision` containing `intent` (`SystemIntentCategory`), `conversationalResponse` (`String?`), `proposedAction` (`ActionProposal?`), `confidence` (`Float`), `referencedEntities` (`[String: String]`), `requiresConfirmation` (`Bool`).
* **Decision Logic:** Asynchronous HTTP POST payload with system prompt enforcing JSON schema to `http://localhost:20128/v1/chat/completions` using model `auto/claude-opus`.
* **Enums & Types:**
  - `SystemIntentCategory`: `socialDialogue`, `generalKnowledge`, `executionTaskProposal`, `systemCapabilityCall`, `contextualFollowUp`, `statusQuery`, `cancellationRequest`, `ambiguousQuery`.
  - `SystemCapabilityID`: `launchApplication`, `setVolumeLevel`, `lockScreen`, `captureScreen`.
  - `ActionProposal`: `.taskExecution(goal:)`, `.resolvePendingInteraction(userInput:)`, `.systemCapability(capabilityID:arguments:)`, `.visualInspection(prompt:)`.
* **Risk Classification:** None inside OmniRouter. Risk classification is delegated to `ActionPolicy.evaluate`.
* **Capability Detection:** Pass-through of static descriptions (`availableCapabilities`) in prompt; no dynamic capability verification.
* **Executor Selection:** None. OmniRouter proposes an action; `ConversationController` selects the execution path.
* **Fallback Behavior:** Catches network/parse errors and returns `TurnOutcome.omniRouteFallback`, triggering `ResponseComposer.compose(input: .degradedService)`.
* **Synchronous / Asynchronous:** Asynchronous (`async throws`).
* **Observability:** Logs `[OmniRoute] Request failed` on error. Traces are represented by `RoutingTrace` (`Core/Conversation/RoutingTrace.swift:23`), but OmniRouter does not construct or emit `RoutingTrace` instances yet.
* **Callers:** `ConversationalEngine.resolveTurn(...)` (`Core/Conversation/ConversationalEngine.swift:142`).
* **Bypasses:**
  1. `ConversationalEngine.resolveTurnFastPath` bypasses OmniRouter for Emergency Stop ("stop"), pending clarifications, confirmations ("yes"/"no"), permissions, status queries ("what's the status"), and continuations.
  2. Direct UI confirmation buttons bypass OmniRouter.

### Answers to 8 Explicit Questions

1. **Does OmniRouter currently route conversation?**  
   **Yes.** Handles `socialDialogue` and `generalKnowledge` by returning first-person conversational text without invoking `TaskManager`.
2. **Does it route direct actions?**  
   **No.** Identifies `systemCapabilityCall`, but `ConversationController` returns a static string without calling `DirectActionEngine`.
3. **Does it route Hermes?**  
   **Indirectly.** Proposes `.taskExecution(goal:)`, which `ConversationController` evaluates through `ActionPolicy` before passing to `TaskManager` to launch Hermes.
4. **Does it route perception?**  
   **No.** Standard prompt defines `visualInspection`, but no screen capture or vision model execution path exists.
5. **Does it understand destructive actions?**  
   **No.** Outputs `requiresConfirmation`, but safety determination is handled exclusively by downstream `ActionPolicy`.
6. **Does it interact with ActionPolicy?**  
   **No.** `ActionPolicy` is invoked downstream by `ConversationController`.
7. **Does it select executors?**  
   **No.** Executor selection is implicitly split across `ConversationController` branches.
8. **Is it actually the central router today?**  
   **No.** It functions as an LLM intent classifier, but does not centralize direct actions, perception, execution dispatch, or observability tracing.

---

## 4. AUDIT NORMAL CONVERSATION

* **Test Utterance:** *"What is the capital of Japan?"*
* **Trace:**
  `PanelContentView` → `ConversationController.handleUserInput` → `ConversationalEngine.resolveTurn` → `DefaultOmniRouteGateway.resolve`
* **Decision:** `intent: .generalKnowledge`, `conversationalResponse: "The capital of Japan is Tokyo, sir."`, `proposedAction: nil`.
* **Return Path:** `ConversationController.handleOmniRouteDecision` receives `.generalKnowledge` → calls `ResponseComposer.compose(input: .generalConversation(text:...))` → returns `ConversationResponse` to UI & `SpeechOutputService`.
* **Hermes Invocation:** **Zero Hermes tasks spawned.** Verified in `PhaseG2Tests.swift:136`.
* **State Separation:** Normal conversation is completely decoupled from `TaskManager` execution.

---

## 5. AUDIT DIRECT ACTIONS

* **Test Utterances:** *"Open Safari."*, *"Create a folder called Test."*, *"Get the current time."*
* **Current Behavior:**
  - `DirectActionEngine` (`Core/Execution/DirectActionEngine.swift:27`) implements native execution for `launchApplication`, `openURL`, `setVolumeLevel`, `lockScreen`, `captureScreen`.
  - However, when `OmniRouteGateway` returns `.systemCapabilityCall`, `ConversationController` executes (`Core/Conversation/ConversationController.swift:613`):
    ```swift
    case .systemCapabilityCall:
        let reply = decision.conversationalResponse ?? "Direct computer action will be available soon, sir."
        let rogerResp = ResponseComposer.compose(input: .generalConversation(text: reply, snapshot: taskManager.activeSnapshot), generationID: genID)
        return ConversationResponse(...)
    ```
* **Bypass / Gap:** `DirectActionEngine` is completely bypassed and unhooked from conversational turns.

---

## 6. AUDIT HERMES INTEGRATION

* **Test Utterance:** *"Organize my Downloads folder."*
* **Trace:**
  `ConversationController` → `ConversationalEngine` → `OmniRouteGateway` → returns `intent: .executionTaskProposal`, `proposedAction: .taskExecution(goal: "Organize my Downloads folder")`.
* **Policy Check:** `ConversationController` passes proposal to `ActionPolicy.evaluate(proposal:context:)` (`Core/Conversation/ActionPolicy.swift:73`) → returns `.allow(reason: .standardTaskExecution)`.
* **Execution Launch:** `ConversationController` calls `taskManager.startTask(request: goal)` (`Core/Tasks/TaskManager.swift:29`).
* **Transport:** `TaskManager` invokes `hermesService.streamRequest(...)` (`Hermes/HermesService.swift:57`) → `HermesCLITransport` executes `/usr/local/bin/hermes chat -q "Organize my Downloads folder" --quiet --source roger`.
* **Output Processing:** Standard stdout/stderr streams to `TaskManager.handleTransportEvent` → `InteractionClassifier.classify` checks output for confirmation/clarification → `TaskManager.onEvent` fires callback to `PanelContentView`.
* **Final Response:** `PanelContentView` calls `ResponseComposer.compose(input: .taskCompleted(resultText:...))` → outputs sanitized string to display and `SpeechOutputService`.
* **Bypass Verification:** Hermes **does NOT own** the final conversational response. All outputs pass through `ResponseComposer.sanitize(...)` to strip internal paths, process IDs, and raw stack traces before display/speech.

---

## 7. AUDIT PERCEPTION / VISUAL AUTOMATION

* **Current Components:**
  - `DirectActionEngine` has `captureScreenshot()` (`Core/Execution/DirectActionEngine.swift:122`) writing a PNG to `~/Desktop`.
  - `OmniRouteGateway` defines `ActionProposal.visualInspection(prompt:)` (`Core/Conversation/OmniRouteGateway.swift:117`).
  - `TurnOutcome` defines `.visualQuery(prompt:)` (`Core/Conversation/TurnOutcome.swift:37`).
* **Trace for "Click the blue Settings button":**
  `ConversationalEngine` passes request to `OmniRouteGateway` → `ConversationController` receives `.visualQuery` or `visualInspection` proposal → triggers hardcoded fallback (`Core/Conversation/ConversationController.swift:311`): *"Visual inspection will be available soon, sir."*
* **Missing Abstractions:**
  1. Perception coordinator protocol (screen capture + OCR/Vision model prompt).
  2. UI element coordinate locator / accessibility action executor.
  3. Integration of perception route into OmniRouter decision matrix.

---

## 8. AUDIT DESTRUCTIVE ACTION SAFETY

* **Test Utterance:** *"Delete the Vedant folder."*
* **Lifecycle Trace:**
  1. User input enters `ConversationController.handleUserInput`.
  2. `OmniRouteGateway` classifies request as `.executionTaskProposal` with `.taskExecution(goal: "Delete the Vedant folder")`.
  3. `ConversationController` invokes `ActionPolicy.evaluate(proposal:context:)` (`Core/Conversation/ActionPolicy.swift:73`).
  4. `ActionPolicy.evaluateGoal` matches `isDestructiveOperation("delete the vedant folder")` → returns `.confirm(reason: .destructiveFileOperation, prompt: "That will delete the Vedant folder. Do you want me to continue, sir?")`.
  5. `ConversationController` calls `taskManager.requestConfirmation(request:prompt:)` (`Core/Tasks/TaskManager.swift:70`).
  6. `TaskManager` transitions task state to `.waitingForConfirmation` **WITHOUT spawning any Hermes process** (`hermesSessionID == nil`).
  7. `ResponseComposer` composes `.confirmationPrompt` response.
  8. If user responds **"Yes"**, `ConversationalEngine.resolveTurnFastPath` returns `.confirmationAnswer(approved: true)` → `TaskManager.resumeActiveTask` launches Hermes.
  9. If user responds **"No"**, `TaskManager.cancelActiveTask` sets state to `.cancelled` (**0 Hermes processes launched**).
* **Safety Verification:** Verified by `ForensicSafetyRegressionTests.swift:26` and `ConfirmationAuditTest.swift:19`. No path bypasses `ActionPolicy` confirmation.

---

## 9. AUDIT TASKMANAGER

* **Event Handlers:** `TaskManager.handleTransportEvent(_:taskID:)` (`Core/Tasks/TaskManager.swift:151`) converts low-level `HermesTransportEvent` into strongly typed `TaskEvent` notifications.
* **Lifecycle Convergence:**
  - Emitters: `HermesService` stdout/stderr stream, manual cancellation, or direct system capability execution.
  - Consumers: `TaskManager.onEvent` listener in `PanelContentView.swift:356`.
  - State Tracking: `TaskSession` tracks `.idle`, `.working`, `.waitingForClarification`, `.waitingForConfirmation`, `.waitingForPermission`, `.completed`, `.failed`, `.cancelled`.
  - Terminal States: `.completed`, `.failed`, `.cancelled` are strictly immutable (`Core/Tasks/TaskManager.swift:158`).
* **Convergence Capability:** All execution paths (Hermes, direct tool, perception) can converge on `TaskManager` session snapshots and events.

---

## 10. AUDIT RESPONSECOMPOSER BOUNDARY

* **Entry Points:** `ResponseComposer.compose(input:generationID:shouldSpeak:shouldDisplay:)` (`Core/Conversation/ResponseComposer.swift:37`).
* **Coverage Analysis:**

| Execution Path | Uses ResponseComposer? | Bypass Detected? |
|---|---|---|
| General Conversation | **Yes** (`ConversationController.swift:428`) | None |
| Hermes Completed Task | **Yes** (`PanelContentView.swift:370`) | None |
| Hermes Failed / Warning | **Yes** (`PanelContentView.swift:361`) | None |
| Direct Tools (Proposed) | **Yes** (`ConversationController.swift:297`) | None |
| Safety Denials | **Yes** (`ConversationController.swift:260`) | None |
| System Errors | **Yes** (`ConversationController.swift:380`) | None |

* **Verification:** Zero response bypasses exist. All user-facing strings are filtered through Markdown removal (`formatDisplay`/`formatSpoken`) and path/token sanitization (`sanitize`).

---

## 11. AUDIT KOKORO BOUNDARY

* **Speech Pipeline Trace:**
  `ResponseComposer` (`spokenText`) → `SpeechOutputService.speak(_:)` (`Services/SpeechOutputService.swift:24`) → `SpeechSynthesizerManager.cleanTextForSpeech` → `KokoroSpeechProvider.speak(_:onFinish:)` (`Services/KokoroSpeechProvider.swift:23`).
* **IPC Protocol:** Framed binary protocol over POSIX pipes: 4-byte magic (`ROGR`) + 16-byte UUID + 1-byte status + 4-byte big-endian payload length + binary WAV payload.
* **Worker Recycling:** `ensureWorkerRunning()` lazily launches `/tmp/kokoro_worker.py` using Python 3.11 (`.venv-kokoro/bin/python`). Stale worker detection and auto-restarting are intact.
* **Fallback:** Automatically falls back to `AppleSpeechProvider` (`AVSpeechSynthesizer`) if Kokoro fails or times out.
* **Boundary Integrity:** Phase-I speech pipeline is 100% hardened and requires zero changes.

---

## 12. AUDIT EXISTING TESTS

### Suite Summary

| Test Suite File | Tested Behavior | Pass / Coverage Status |
|---|---|---|
| `PhaseG2Tests.swift` | OmniRoute configuration, LLM decision parsing, dialogue/knowledge isolation, Hermes task dispatch, fast-path safety, degraded fallbacks | **PASSED** (14/14 tests) |
| `PhaseG3Tests.swift` | ContextManager turn history, referent registration, decay scoring, pronoun resolution (`it`/`there`), ambiguity detection | **PASSED** (13/13 tests) |
| `ForensicSafetyRegressionTests.swift` | Destructive action confirmation blocking, identity preservation, path sanitization, TTS failure isolation | **PASSED** (10/10 tests) |
| `ConfirmationAuditTest.swift` | Rejection ("No"), ambiguous ("Maybe"), and approval ("Yes") confirmation state machines | **PASSED** (4/4 tests) |
| `ActionPolicyTests.swift` | Risk classification (ALLOW / CONFIRM / DENY) for credentials, financial, destructive, and safe reads | **PASSED** |
| `ResponseComposerTests.swift` | Markdown formatting, spoken vs display formatting, absolute path sanitization, token redaction | **PASSED** |
| `KokoroTests.swift` | Binary IPC framing, worker lifecycle, WAV audio playback, fallback trigger | **PASSED** |

### Missing Coverage for Phase II-A
1. Direct tool execution routing via OmniRouter (`DirectActionEngine` integration).
2. Tracing emission (`RoutingTrace` logging for every turn).
3. Perception route selection and execution fallback tests.

---

## 13. CURRENT ARCHITECTURE DIAGRAM

```
                         ┌───────────────────────────┐
                         │   USER (Voice / Text)     │
                         └─────────────┬─────────────┘
                                       │
                                       ▼
                         ┌───────────────────────────┐
                         │    PanelContentView       │
                         └─────────────┬─────────────┘
                                       │
                                       ▼
                         ┌───────────────────────────┐
                         │ ConversationController    │
                         └─────────────┬─────────────┘
                                       │
               ┌───────────────────────┴───────────────────────┐
               │ Fast Path Safety (<1ms)                       │ Async Semantic Gateway
               ▼                                               ▼
┌──────────────────────────────┐              ┌─────────────────────────────────┐
│ ConversationalEngine         │              │ DefaultOmniRouteGateway         │
│ (Stop/Cancel/Confirm/Status) │              │ (http://localhost:20128/v1)     │
└──────────────┬───────────────┘              └────────────────┬────────────────┘
               │                                               │
               │                                               ▼
               │                              ┌─────────────────────────────────┐
               │                              │ ConversationDecision            │
               │                              └────────────────┬────────────────┘
               │                                               │
               │               ┌───────────────────────────────┼───────────────────────────────┐
               │               │ Social / Knowledge            │ ExecutionTaskProposal         │ Direct Action / Perception
               │               ▼                               ▼                               ▼
               │  ┌──────────────────────────┐    ┌──────────────────────────┐   ┌───────────────────────────┐
               │  │ Direct Text Reply        │    │ ActionPolicy.evaluate    │   │ [STUB]                    │
               │  └────────────┬─────────────┘    └────────────┬─────────────┘   │ "Available soon, sir."    │
               │               │                               │                 └─────────────┬─────────────┘
               │               │                               ▼                               │
               │               │                  ┌──────────────────────────┐                 │
               │               │                  │ TaskManager.startTask    │                 │
               │               │                  └────────────┬─────────────┘                 │
               │               │                               │                               │
               │               │                               ▼                               │
               │               │                  ┌──────────────────────────┐                 │
               │               │                  │ HermesService            │                 │
               │               │                  │ (hermes chat -q)         │                 │
               │               │                  └────────────┬─────────────┘                 │
               │               │                               │                               │
               └───────────────┼───────────────────────────────┼───────────────────────────────┘
                               │                               │
                               ▼                               ▼
                         ┌───────────────────────────────────────────┐
                         │             ResponseComposer              │
                         │    (Markdown strip, tone, path sanitize) │
                         └─────────────────────┬─────────────────────┘
                                               │
                                               ▼
                         ┌───────────────────────────────────────────┐
                         │            SpeechOutputService            │
                         └─────────────────────┬─────────────────────┘
                                               │
                                               ▼
                         ┌───────────────────────────────────────────┐
                         │ KokoroSpeechProvider → IPC kokoro_worker │
                         └───────────────────────────────────────────┘
```

---

## 14. CURRENT ROUTING MATRIX

| Request Utterance | Current Route | OmniRouter Involved? | Executor Component | Verification Mechanism | ResponseComposer Used? |
|---|---|---|---|---|---|
| *"What is 25 × 18?"* | Conversation | **Yes** | `DefaultOmniRouteGateway` | LLM Confidence | **Yes** |
| *"Open Safari"* | System Capability (Stubbed) | **Yes** | None (Returns placeholder string) | None | **Yes** |
| *"Create folder"* | Agentic Task | **Yes** | `TaskManager` → `HermesService` | `ActionPolicy` + Hermes stdout | **Yes** |
| *"Organize Downloads"* | Agentic Task | **Yes** | `TaskManager` → `HermesService` | `ActionPolicy` + Hermes stdout | **Yes** |
| *"Find screenshots"* | Agentic Task | **Yes** | `TaskManager` → `HermesService` | `ActionPolicy` + Hermes stdout | **Yes** |
| *"Click blue button"* | Perception (Stubbed) | **Yes** | None (Returns placeholder string) | None | **Yes** |
| *"Delete folder"* | Destructive Action | **Yes** | `ActionPolicy` (CONFIRM) → `TaskManager` | `ActionPolicy` confirmation gate | **Yes** |
| *"Send email"* | Agentic Task | **Yes** | `TaskManager` → `HermesService` | `ActionPolicy` + Hermes stdout | **Yes** |

---

## 15. DUPLICATED / COMPETING ROUTING LOGIC

1. **`IntentRouter` (`Core/Conversation/IntentRouter.swift:4`)**: Static enum classifier evaluating regex keywords (`cancelTask`, `statusQuery`, `continueTask`, `startTask`). Unused by `ConversationController`, creating dead/competing routing logic.
2. **`ConversationalEngine.resolveTurnFastPath` (`Core/Conversation/ConversationalEngine.swift:15`)**: Duplicates keyword cancellation and status checking inline.
3. **`InteractionClassifier` (`Core/Conversation/InteractionClassifier.swift:13`)**: Post-execution text classifier parsing Hermes output for clarification/confirmation prompts, overlapping with `ActionPolicy` pre-execution checks.

---

## 16. PHASE-II ARCHITECTURAL GAPS

### P0 — Critical Architectural Gaps
* **G-P0-1:** `DirectActionEngine` (`Core/Execution/DirectActionEngine.swift:27`) is unhooked from OmniRouter decisions. System capability requests fail to execute native macOS commands.

### P1 — Required for Phase II-A
* **G-P1-1:** `OmniRouteGateway` decision output is not translated into the unified `RoutingCategory` and `RoutingExecutor` enums already declared in `Core/Conversation/RoutingTrace.swift`.
* **G-P1-2:** Lack of explicit trace logging (`RoutingTrace`) for every conversational turn resolution.
* **G-P1-3:** `IntentRouter.swift` remains in codebase as legacy dead code, creating developer ambiguity.

### P2 — Useful Later
* **G-P2-1:** Absence of a visual perception coordinator interface to handle screen inspection requests.

### P3 — Future Enhancement
* **G-P3-1:** Dynamic capability registration allowing macOS CLI tools to advertise intent handlers at runtime.

---

## 17. PRIORITIZED FINDINGS

1. **High Priority (Wiring & Execution):** Direct macOS actions (`launchApplication`, `openURL`, `setVolumeLevel`, `lockScreen`, `captureScreen`) must be routed directly to `DirectActionEngine` without starting heavyweight Hermes agentic tasks.
2. **Medium Priority (Observability):** `ConversationController` should emit `RoutingTrace` structs for every turn to make routing decisions 100% transparent during unit tests and debugging.
3. **Low Priority (Code Hygiene):** Deprecate or integrate `IntentRouter.swift` to eliminate competing classifier definitions.

---

## 18. MINIMUM PHASE-II-A IMPLEMENTATION

To achieve complete conversational routing and execution without structural rewrites:

1. **Reuse Existing Types in `RoutingTrace.swift`:**
   - Map `SystemIntentCategory` and `ActionProposal` inside `ConversationController` directly to `RoutingCategory` (`.conversation`, `.directAction`, `.agenticTask`, `.visualAction`, `.destructiveAction`, `.confirmationRequired`) and `RoutingExecutor` (`.localConversation`, `.directTool`, `.hermes`, `.perception`, `.policyGate`).
2. **Wire `DirectActionEngine` in `ConversationController`:**
   - Modify `handleOmniRouteDecision` for `case .systemCapabilityCall` to pass `SystemCapabilityID` and arguments to `DirectActionEngine.execute(...)`.
   - Wrap the resulting `DirectActionResult` into `ResponseComposer.compose(input: .taskCompleted(...))` to return natural spoken and display output.
3. **Emit `RoutingTrace` on Turn Resolution:**
   - Record a `RoutingTrace` instance on every completed `ConversationController.handleUserInput` turn for auditability.

---

## 19. EXACT FILES LIKELY TO CHANGE (IN PHASE II-A IMPLEMENTATION)

* `Core/Conversation/ConversationController.swift` (Wire `DirectActionEngine`, construct `RoutingTrace`)
* `Core/Conversation/OmniRouteGateway.swift` (Enhance prompt mapping for direct capability actions)
* `Core/Conversation/IntentRouter.swift` (Mark deprecated or alias to `ConversationalEngine`)
* `Tests/IntentRouterTests.swift` (Update tests to reflect unified routing)

---

## 20. FILES THAT SHOULD NOT CHANGE

* `Core/Conversation/ResponseComposer.swift` (Hardened tone, Markdown formatting, path sanitization)
* `Core/Conversation/ActionPolicy.swift` (Hardened ALLOW / CONFIRM / DENY safety gate)
* `Core/Tasks/TaskManager.swift` (Hardened task session state machine & lifecycle)
* `Hermes/HermesCLITransport.swift` (Hardened async process & SIGTERM/SIGKILL handler)
* `Services/KokoroSpeechProvider.swift` (Hardened framing binary IPC & Python worker manager)
* `Services/SpeechOutputService.swift` (Hardened Kokoro + Apple TTS fallback orchestrator)
* `Tests/ForensicSafetyRegressionTests.swift` (Phase-I safety regression suite)
* `Tests/ConfirmationAuditTest.swift` (Phase-I confirmation audit suite)

---

## 21. PROPOSED PHASE-II-A TEST MATRIX

| Test Case Name | Targeted Component | Verification Criteria |
|---|---|---|
| `testDirectActionLaunchApplication` | `DirectActionEngine` | "Open Safari" executes `DirectActionEngine.execute` and returns "Opened Safari" without launching Hermes |
| `testDirectActionSetVolume` | `DirectActionEngine` | "Set volume to 50" calls `osascript` via `DirectActionEngine` |
| `testRoutingTraceEmission` | `RoutingTrace` | Every turn resolution produces a valid `RoutingTrace` with correct `RoutingCategory` and `RoutingExecutor` |
| `testDirectActionSafetyGating` | `ActionPolicy` | Destructive direct actions are confirmed before `DirectActionEngine` execution |
| `testPhaseIIRegression` | All Systems | All 10 `ForensicSafetyRegressionTests` and 14 `PhaseG2Tests` continue to pass 100% |

---

## 22. FINAL RECOMMENDATION & DECISION

### Architectural Classification
**B — PARTIALLY CENTRALIZED / CONTROLLED REFACTOR**

### Evidence-Backed Justification
1. **Centralized Foundation Already Intact:** `ConversationController` currently handles all user input turns, passes non-fast-path requests through `OmniRouteGateway`, enforces safety via `ActionPolicy`, and processes all outputs through `ResponseComposer` and `KokoroSpeechProvider`.
2. **Isolated Execution Gap:** `DirectActionEngine` exists as a standalone execution engine, but is unhooked in `ConversationController`, leaving direct macOS action requests stubbed.
3. **No Major Rewrite Required:** Re-architecting or replacing `ConversationController`, `TaskManager`, or `ResponseComposer` is unnecessary. A minor, controlled extension connecting `OmniRouteGateway` capability proposals to `DirectActionEngine` and emitting existing `RoutingTrace` structures will fully achieve the Phase II-A objectives safely.
