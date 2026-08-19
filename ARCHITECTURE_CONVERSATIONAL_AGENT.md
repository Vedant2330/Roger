Give # ROGER — CONVERSATIONAL AGENT LAYER ARCHITECTURE & IMPLEMENTATION PLAN

**Version:** 1.0.0  
**Target Engine:** Hermes CLI (`hermes chat`)  
**Platform:** macOS 14.0+ (Swift 5.9 / SwiftUI)  
**Status:** Architecture Blueprint (Planning Only — Zero Code Modifications Performed)  

---

## 1. EXECUTIVE SUMMARY

### 1.1 Vision
Roger is evolving from a synchronous voice request-response wrapper into a **Conversational Task Orchestration Layer**. Under this new paradigm:
- **Roger** owns user interaction, voice speech recognition, task lifecycle management, status reporting, intent classification, prompt routing, background persistence, and immediate conversational acknowledgements.
- **Hermes** remains the autonomous execution brain, handling multi-step reasoning, planning, tool usage, and task execution.

### 1.2 Core Architectural Principles
1. **Hermes Unification without Redesign**: Hermes internals and CLI mechanisms are preserved. Roger wraps `hermes chat` execution asynchronously using `--resume <sessionId>` for task continuation.
2. **Immediate Conversational Feedback**: Voice requests trigger deterministic, low-latency immediate acknowledgements (e.g., *"On it, sir. Organizing your screenshots now."*) before Hermes process execution completes.
3. **Local Intent & Status Resolution**: Status queries (*"What's the status?"*) and cancellation commands (*"Stop"*) are intercepted and resolved locally by Roger without dispatching redundant queries to Hermes.
4. **Decoupled Window Lifecycle**: Tasks run independently of `NSPanel` visibility. Hiding the floating panel via `⌥ Space` or `Esc` does not interrupt background Hermes tasks.
5. **Strict Process Isolation**: Roger strictly manages only its own spawned child `Process` instances and process groups (`-PID`). Global process termination commands (`killall`, `pkill`) are strictly forbidden.

---

## 2. CURRENT ARCHITECTURE AUDIT

The existing Roger v0.x codebase provides a stable, verified foundation:

### 2.1 Component Breakdown
- **`AppState` (`Core/AppState.swift`)**: MainActor `@Observable` object tracking UI state (`ViewState`: `.idle`, `.listening`, `.thinking`, `.working`, `.response`, `.speaking`, `.error`), interaction mode (`.voice`/`.text`), panel visibility, live transcript, and audio level.
  - *Audit Finding*: Currently combines UI view states with execution states. `.thinking` / `.working` directly blocks `SpeechManager` listening.
- **`HermesService` (`Hermes/HermesService.swift`)**: MainActor `@Observable` wrapping `HermesTransport`. Manages `activeTask`, `currentGenerationId` (UUID for stale callback protection), and `currentSessionId`.
  - *Audit Finding*: `sendRequest()` is blocking/synchronous (`try await task.value`). Only one in-flight request is supported. Calling `sendRequest()` automatically cancels any existing in-flight task.
- **`HermesCLITransport` (`Hermes/HermesCLITransport.swift`)**: Executes `hermes chat -q <query> --quiet --source roger [--resume <sessionId>]`.
  - *Audit Finding*: Captures process `stdout` and `stderr` synchronously via `readDataToEndOfFile()` inside `process.terminationHandler`. No real-time output streaming or incremental progress parsing exists.
- **`SpeechManager` (`Services/SpeechManager.swift`)**: Apple `SFSpeechRecognizer` + `AVAudioEngine` with a 1.4s silence timer and `activeGenerationId` protection.
  - *Audit Finding*: Designed for single request-response listening cycles. When `AppState` switches to `.thinking`, `SpeechManager` is stopped.
- **`SpeechOutputService` (`Services/SpeechOutputService.swift`)**: Primary ElevenLabs TTS with automatic fallback to Apple `AVSpeechSynthesizer`. Protected by `activeGenerationId`.
- **`PanelManager` (`UI/PanelManager.swift`) & `PanelContentView` (`UI/Views/PanelContentView.swift`)**: Floating `NSPanel` manager with adaptive state dimensions, transparent window backing, single continuous border, and titlebar integration.

---

## 3. CURRENT LIMITATIONS

1. **Synchronous Blocking Pipeline**: User speech → Recognition → Hermes request → Blocking wait → Final response → TTS playback. Roger is completely deaf and mute while Hermes works.
2. **Inability to Interrogate Active Tasks**: A user cannot ask *"What's the status?"* or *"What are you working on?"* while Hermes runs.
3. **No Clarification or Confirmation Routing**: If Hermes requests clarification or confirmation for a destructive action, Roger has no mechanism to surface the prompt or route the user's voice reply back into the active `--resume <sessionId>`.
4. **Lack of Immediate Acknowledgment**: The user must wait silently for Hermes to finish before hearing any speech output.
5. **UI-Coupled Execution**: Closing or hiding the panel risks interrupting task lifecycle management if not properly decoupled.

---

## 4. PROPOSED ARCHITECTURE

The new **Conversational Agent Layer** sits between the UI/Voice layer and the `HermesService` execution engine.

```
 ┌────────────────────────────────────────────────────────────────────────┐
 │                              USER (Voice / Text)                       │
 └───────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
 ┌────────────────────────────────────────────────────────────────────────┐
 │                      VOICE & UI INTERACTION LAYER                      │
 │    SpeechManager  │  SpeechOutputService  │  PanelContentView (UI)     │
 └───────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
 ┌────────────────────────────────────────────────────────────────────────┐
 │                   CONVERSATIONAL ORCHESTRATION LAYER                   │
 │                                                                        │
 │   ┌──────────────────────┐              ┌──────────────────────────┐   │
 │   │    IntentRouter      │─────────────►│  AcknowledgementEngine   │   │
 │   └──────────┬───────────┘              └──────────────────────────┘   │
 │              │                                                         │
 │              ▼                                                         │
 │   ┌──────────────────────┐              ┌──────────────────────────┐   │
 │   │     TaskManager      │◄────────────►│       TaskSession        │   │
 │   └──────────┬───────────┘              └──────────────────────────┘   │
 └──────────────┼─────────────────────────────────────────────────────────┘
                │
                ▼
 ┌────────────────────────────────────────────────────────────────────────┐
 │                        HERMES EXECUTION ENGINE                         │
 │                                                                        │
 │   ┌──────────────────────┐              ┌──────────────────────────┐   │
 │   │    HermesService     │─────────────►│    HermesStreamParser    │   │
 │   └──────────┬───────────┘              └──────────────────────────┘   │
 │              │                                                         │
 │              ▼                                                         │
 │   ┌────────────────────────────────────────────────────────────────┐   │
 │   │   HermesCLITransport (Async Pipe Stream & -PID SIGTERM/SIGKILL)   │   │
 │   └────────────────────────────────────────────────────────────────┘   │
 └────────────────────────────────────────────────────────────────────────┘
```

---

## 5. COMPONENT RESPONSIBILITIES

### 5.1 `TaskManager` (New Engine Core)
- **Role**: Central stateful coordinator for task execution, lifecycle tracking, background persistence, and status generation.
- **Responsibilities**:
  - Maintains the active `TaskSession`.
  - Accepts user intents from `IntentRouter`.
  - Dispatches tasks to `HermesService`.
  - Updates `TaskSnapshot` based on incoming `TaskEvent` streams from Hermes.
  - Generates status summaries for local user queries.
  - Decoupled from SwiftUI view lifecycles (`@MainActor` app-scoped singleton).

### 5.2 `TaskSession` & `TaskSnapshot` (Data Models)
- **Role**: Represent live task execution state and provide an immutable snapshot for UI bindings.
- **Responsibilities**:
  - Store `taskId` (UUID), `hermesSessionId` (String?), `originalQuery`, `currentState` (`TaskState`), `startedAt`, `lastUpdatedAt`, `activitySummary`, `clarificationPrompt`, and `confirmationPrompt`.

### 5.3 `IntentRouter` (Utterance Classifier)
- **Role**: Evaluates recognized user speech against the current `TaskSession` state.
- **Responsibilities**:
  - Classifies utterances into one of eight distinct intents (`.newTask`, `.statusQuery`, `.cancellation`, `.clarificationAnswer`, `.confirmationResponse`, `.modification`, `.conversational`, `.unknown`).
  - Intercepts local intents (`.statusQuery`, `.cancellation`) to bypass Hermes dispatch.

### 5.4 `AcknowledgementEngine` (Instant Feedback)
- **Role**: Provides immediate voice feedback before long-running Hermes operations complete.
- **Responsibilities**:
  - Formulates natural, conversational acknowledgement text based on intent type and original query.
  - Triggers immediate TTS via `SpeechOutputService`.

### 5.5 `HermesStreamParser` (Event Normalization)
- **Role**: Reads standard output and standard error streams line-by-line from `HermesCLITransport`.
- **Responsibilities**:
  - Parses structured output, line markers, session ID emissions, and prompt patterns into strongly-typed `TaskEvent` values.

---

## 6. TASK STATE MACHINE

### 6.1 State Definitions
```
               ┌──────────────┐
               │     IDLE     │
               └──────┬───────┘
                      │ User Query / New Task
                      ▼
               ┌──────────────┐
               │ ACKNOWLEDGING│
               └──────┬───────┘
                      │ Immediate TTS Started
                      ▼
               ┌──────────────┐
         ┌────►│   WORKING    │◄────┐
         │     └──────┬───────┘     │
         │            │             │
Clarification         │ Prompt      │ Confirmation
Provided              │ Detected    │ Provided
         │            ▼             │
         │     ┌──────────────┐     │
         ├─────│  WAITING_FOR │     │
         │     │CLARIFICATION │     │
         │     └──────────────┘     │
         │                          │
         │     ┌──────────────┐     │
         └─────│  WAITING_FOR │─────┘
               │ CONFIRMATION │
               └──────────────┘
                      │ Task Completed / Failed / Cancelled
                      ▼
        ┌───────────────────────────┐
        │ COMPLETED / FAILED / CANCEL│
        └─────────────┬─────────────┘
                      │ Reset
                      ▼
               ┌──────────────┐
               │     IDLE     │
               └──────────────┘
```

- **`idle`**: No active task running. System ready for input.
- **`acknowledging`**: User request received; immediate voice acknowledgement being spoken.
- **`working`**: Hermes process active; performing reasoning or tool execution.
- **`waitingForClarification`**: Hermes requires additional information; waiting for user voice reply.
- **`waitingForConfirmation`**: Hermes requires permission for a destructive/sensitive operation.
- **`completed`**: Task finished successfully; final output available.
- **`failed`**: Task encountered an unrecoverable error or non-zero exit code.
- **`cancelled`**: Task explicitly terminated by user or emergency stop.

### 6.2 State Transition Matrix

| Current State | Trigger Event | Target State | Action / Side Effects |
| :--- | :--- | :--- | :--- |
| `idle` | `.submitQuery(text)` | `acknowledging` | Create `TaskSession`, trigger `AcknowledgementEngine`. |
| `acknowledging` | `.ackSpoken` | `working` | Launch `HermesCLITransport` process in background. |
| `working` | `.event(.clarification(prompt))` | `waitingForClarification` | Speak clarification prompt via TTS, activate `SpeechManager`. |
| `working` | `.event(.confirmation(prompt))` | `waitingForConfirmation` | Surface confirmation prompt, activate `SpeechManager`. |
| `working` | `.event(.completed(result))` | `completed` | Speak completion summary, set `hermesSessionId`. |
| `working` | `.event(.failed(error))` | `failed` | Speak error summary, set error message. |
| `working` / `waiting...` | `.cancel` | `cancelled` | SIGTERM/SIGKILL active Hermes process, stop TTS. |
| `waitingForClarification`| `.submitAnswer(text)` | `working` | Resume Hermes session (`--resume <id> -q <text>`). |
| `waitingForConfirmation` | `.submitChoice(approved)` | `working` | Resume Hermes session (`--resume <id> -q <yes/no>`). |

### 6.3 Invalid Transitions
- `idle` → `working` (Must transition through `acknowledging` or explicit task initialization).
- `completed` → `waitingForClarification` (Cannot request clarification on finished tasks).
- `cancelled` → `working` (Cancelled tasks cannot be resumed directly without a new query).

---

## 7. CONVERSATION ROUTING

### 7.1 Utterance Classification Engine (`IntentRouter`)

When a user speaks while a `TaskSession` is active, the `IntentRouter` evaluates the transcript:

```swift
public enum UserIntent: Equatable {
    case newTask(query: String)
    case statusQuery
    case cancellation
    case clarificationAnswer(text: String)
    case confirmationResponse(approved: Bool)
    case taskModification(adjustment: String)
    case conversational(text: String)
}
```

### 7.2 Decision Matrix

```
                          ┌───────────────────────────┐
                          │ User Utterance Recognized │
                          └─────────────┬─────────────┘
                                        │
                                        ▼
                          ┌───────────────────────────┐
                          │ Active Task Running?      │
                          └──────┬─────────────┬──────┘
                                 │ NO          │ YES
                                 ▼             ▼
                          ┌───────────┐   ┌───────────────────────────┐
                          │ New Task  │   │ Evaluate Intent Router    │
                          └───────────┘   └────────────┬──────────────┘
                                                       │
         ┌──────────────────┬──────────────────┼──────────────────┬──────────────────┐
         │                  │                  │                  │                  │
         ▼                  ▼                  ▼                  ▼                  ▼
  [.cancellation]    [.statusQuery]    [.clarification]   [.confirmation]      [.newTask]
         │                  │                  │                  │                  │
         ▼                  ▼                  ▼                  ▼                  ▼
  Cancel Active      Speak Local        Route Answer to    Route Approval     Cancel Old Task,
  Task Immediately   TaskSnapshot       Active Session     to Active Session  Start New Task
```

#### Routing Rules:
1. **Cancellation Keywords** (*"Stop"*, *"Cancel"*, *"Emergency stop"*, *"Never mind"*):
   - Immediately terminates active Hermes process, stops speech output, transitions task to `.cancelled`.
2. **Status Keywords** (*"What's the status?"*, *"What are you doing?"*, *"How's it going?"*, *"Progress report"*):
   - Intercepted locally. `TaskManager` reads `TaskSnapshot.activitySummary` and speaks local status (e.g., *"Still working, sir. Currently scanning the July screenshots folder."*). Hermes process is **not** interrupted or queried.
3. **Clarification Context** (Active state == `.waitingForClarification`):
   - User utterance is captured as the answer and routed directly to `HermesCLITransport` via `sendRequest(text, sessionId: currentSessionId)`.
4. **Confirmation Context** (Active state == `.waitingForConfirmation`):
   - Affirmative (*"Yes"*, *"Proceed"*, *"Go ahead"*, *"Do it"*) → Routes `"yes"` to `--resume <sessionId>`.
   - Negative (*"No"*, *"Don't do that"*, *"Stop"*) → Routes `"no"` to `--resume <sessionId>` or cancels task.
5. **New Task / Override** (*"Actually, do X instead"*, *"New task: Y"*):
   - Active task is cancelled cleanly; new task pipeline is initialized.

---

## 8. HERMES INTEGRATION STRATEGY

### 8.1 Asynchronous CLI Process Streaming
`HermesCLITransport` will be upgraded from blocking `readDataToEndOfFile()` to asynchronous pipe streaming using `AsyncStream<String>`:

```swift
public protocol HermesTransport: Sendable {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse
    func streamRequest(_ query: String, sessionId: String?) -> AsyncThrowingStream<HermesStreamEvent, Error>
    func cancelCurrentRequest() async
    func checkAvailability() async -> Bool
}
```

### 8.2 Line-by-Line Parsing (`HermesStreamParser`)
As `stdout` and `stderr` chunks are read:
- `stderr` line `session_id: <id>` → Captures `sessionId` immediately.
- `stdout` line `[PROGRESS] <text>` or tool execution markers → Emits `TaskEvent.progress(text)`.
- `stdout` line `[PROMPT:CLARIFY] <question>` → Emits `TaskEvent.clarificationRequested(question)`.
- `stdout` line `[PROMPT:CONFIRM] <question>` → Emits `TaskEvent.confirmationRequested(question)`.
- `stdout` final text output → Emits `TaskEvent.completed(text)`.

### 8.3 Preservation of Process Ownership and Safe Cancellation
- `HermesCLITransport` retains the exact process group SIGTERM/SIGKILL sequence:
  1. `proc.terminate()`
  2. `kill(-pid, SIGTERM)` & `kill(pid, SIGTERM)`
  3. 200ms grace period Task.sleep
  4. If still running: `kill(-pid, SIGKILL)` & `kill(pid, SIGKILL)`
- Ensures **zero** accidental global process termination (`killall hermes` remains prohibited).

---

## 9. TASK / EVENT DATA MODEL

```swift
import Foundation

public struct TaskSession: Identifiable, Sendable {
    public let id: UUID
    public var hermesSessionId: String?
    public let originalQuery: String
    public var state: TaskState
    public var activitySummary: String
    public let startedAt: Date
    public var lastUpdatedAt: Date
    public var clarificationPrompt: String?
    public var confirmationPrompt: String?
    public var resultText: String?
    public var errorText: String?

    public init(id: UUID = UUID(), originalQuery: String) {
        self.id = id
        self.originalQuery = originalQuery
        self.state = .idle
        self.activitySummary = "Initializing task..."
        self.startedAt = Date()
        self.lastUpdatedAt = Date()
    }
}

public struct TaskSnapshot: Sendable, Equatable {
    public let taskId: UUID
    public let hermesSessionId: String?
    public let query: String
    public let state: TaskState
    public let activitySummary: String
    public let elapsedTime: TimeInterval
    public let promptText: String?
    public let resultText: String?
    public let errorText: String?
}

public enum TaskState: String, Codable, Sendable, Equatable {
    case idle
    case acknowledging
    case working
    case waitingForClarification
    case waitingForConfirmation
    case completed
    case failed
    case cancelled
}

public enum TaskEvent: Sendable {
    case sessionAssigned(sessionId: String)
    case progress(activity: String)
    case clarificationRequested(prompt: String)
    case confirmationRequested(prompt: String)
    case completed(response: String)
    case failed(error: String)
}
```

---

## 10. CLARIFICATION & CONFIRMATION FLOW

### 10.1 Clarification Sequence

```
User               Roger (TaskManager)           Hermes CLI
 │                        │                          │
 │  "Organize documents"  │                          │
 ├───────────────────────►│  Starts Task (Session A) │
 │                        ├─────────────────────────►│  hermes chat -q "Organize documents"
 │                        │                          │  (Processes...)
 │                        │                          │  Outputs: "[PROMPT:CLARIFY] Which folder?"
 │                        │◄─────────────────────────┤
 │                        │ State -> waitingForClarification
 │ "Which folder should   │                          │
 │  I use, sir?"          │                          │
 ◄────────────────────────┤                          │
 │                        │                          │
 │ "Use the July folder"  │                          │
 ├───────────────────────►│ Parses Answer            │
 │                        ├─────────────────────────►│  hermes chat -q "Use the July folder" --resume "Session A"
 │                        │ State -> working         │  (Resumes execution...)
```

---

## 11. STATUS SYSTEM

### 11.1 Local Snapshot Maintenance
The `TaskManager` maintains `TaskSnapshot` updated in real time by `TaskEvent` emissions.

### 11.2 Natural Voice Status Generation
When the user asks *"What's the status?"*, `TaskManager` formats a localized, concise voice response:
- **State `.working`**: *"Still working, sir. \(taskSnapshot.activitySummary)"*
- **State `.waitingForClarification`**: *"I'm waiting for your reply regarding: \(taskSnapshot.promptText ?? "the request")"*
- **State `.waitingForConfirmation`**: *"Hermes is waiting for your confirmation to proceed."*
- **State `.completed`**: *"The task completed successfully, sir."*

*Rule*: Never fake percentage progress. If granular progress is unavailable from Hermes, report elapsed time and current high-level status (e.g., *"Hermes has been processing your request for 12 seconds."*).

---

## 12. BACKGROUND TASK LIFECYCLE

### 12.1 Panel Independence
`TaskManager` operates independently of `PanelManager`.
- If the user closes the panel (`Esc` or `⌥ Space`), `PanelManager.hidePanel()` sets UI visibility to `.hidden`.
- The background `TaskSession` and child `Process` continue execution uninterrupted.

### 12.2 Re-Summoning & Notification
- When `⌥ Space` is pressed while a task is running in the background, `PanelContentView` inspects `TaskManager.activeSnapshot` and immediately presents the active `working` or `waitingForClarification` interface.
- Upon background task completion, Roger can emit an audio completion chime or update the menu bar icon badge.

---

## 13. CANCELLATION & EMERGENCY STOP

### 13.1 Scoped Cancellation Mechanics
When Emergency Stop or user cancellation is triggered:
1. `SpeechManager.stopListeningImmediately()` halts audio capture.
2. `SpeechOutputService.stopSpeaking()` interrupts active TTS playback.
3. `TaskManager.cancelActiveTask()` calls `HermesService.cancelCurrentRequest()`.
4. `HermesCLITransport` sends SIGTERM to the process group `-PID`, followed by 200ms grace period and SIGKILL if required.
5. `TaskSession` state updates to `.cancelled`.
6. UI transitions cleanly to `.idle`.

---

## 14. CONCURRENCY & STALE CALLBACK PROTECTION

### 14.1 Dual-UUID Guard Pattern
Every task execution step is validated against two UUID tokens:
1. `task.id` (UUID): Identifies the overall user task session.
2. `generationId` (UUID): Identifies the specific execution iteration / TTS request.

```swift
guard currentTaskId == task.id && currentGenerationId == generation else {
    print("[TaskManager] Stale callback ignored.")
    return
}
```

This guarantees that late-arriving output from a cancelled or previous task cannot mutate the state of a newer task.

---

## 15. UI DATA CONTRACT

`PanelContentView` binds dynamically to `TaskManager.activeSnapshot`:

- **State `.working`**: Displays subtle activity indicator, elapsed time, current `activitySummary`, and prominent `[ Stop Work ]` button.
- **State `.waitingForClarification` / `.waitingForConfirmation`**: Displays Hermes prompt text prominently, highlights microphone ring for voice input, and provides action buttons (`[ Allow ]` / `[ Cancel ]` or `[ Speak Reply ]`).
- **State `.completed`**: Displays final response text with copy and TTS action buttons.

---

## 16. VOICE INTERACTION CONTRACT

1. **Immediate Acknowledgement**: Spoken within < 200ms of user command completion.
2. **Status Interruption**: Status queries answer immediately without stopping background work.
3. **Conversational Turn-Taking**: Clarification prompts automatically arm `SpeechManager` listening upon TTS completion.
4. **No Excessive Chatter**: Routine progress updates update UI silently; voice output is reserved for acknowledgements, prompts, completions, and explicit user queries.

---

## 17. FAILURE HANDLING

| Failure Mode | Detection | Recovery / Fallback |
| :--- | :--- | :--- |
| Hermes process crash (exit code != 0) | `terminationStatus != 0` in `HermesCLITransport` | Transition `TaskSession` to `.failed`, display error, speak brief failure notice. |
| ElevenLabs API failure | Network error / HTTP error | `SpeechOutputService` automatically falls back to local `AppleSpeechProvider`. |
| Mic permission revoked | `AVCaptureDevice` access check | Surface permission error card with button to switch to Type Mode. |
| Stale process output | UUID mismatch check | Silently drop stale events; process isolated. |
| Session resume invalid | Hermes CLI error on `--resume` | Clear session ID, retry query as fresh session. |

---

## 18. SECURITY & PRIVACY

1. **Process Isolation**: Only child processes spawned by Roger's `HermesCLITransport` instance are tracked and terminated.
2. **No Persistent Screen Capture**: Ephemeral screen context is passed only when explicitly authorized by the user per command.
3. **Local Token Security**: API keys (ElevenLabs, Hermes) remain in system keychain / environment variables without disk logging.

---

## 19. MIGRATION PLAN

Implementation must proceed in strict, isolated phases:

```
┌─────────┐    ┌─────────┐    ┌─────────┐    ┌─────────┐    ┌─────────┐
│ Phase A │───►│ Phase B │───►│ Phase C │───►│ Phase D │───►│ Phase E │
└─────────┘    └─────────┘    └─────────┘    └─────────┘    └─────────┘
  Task Data      Async CLI       Task          Intent        UI / Voice
  Models &       Streaming     Manager &       Router &      Integration
  State Engine                Execution      Acknowledge   & Testing
```

- **Phase A**: Add `TaskSession`, `TaskSnapshot`, `TaskState`, `TaskEvent` models to `RogerCore`.
- **Phase B**: Add `AsyncStream` output reading to `HermesCLITransport` & `HermesStreamParser`.
- **Phase C**: Implement `TaskManager` and task state machine in `RogerCore`.
- **Phase D**: Build `IntentRouter` and `AcknowledgementEngine`.
- **Phase E**: Wire `TaskManager` into `AppState`, `PanelContentView`, and `AppDelegate`.
- **Phase F**: Full test suite execution and validation.

---

## 20. TESTING STRATEGY

The following 20 test cases must be implemented in the test target:

1. `testTaskSessionInitialization()`
2. `testImmediateAcknowledgementGeneration()`
3. `testHermesAsyncStreamOutput()`
4. `testTaskCompletionLifecycle()`
5. `testTaskFailureHandling()`
6. `testStatusQueryLocalIntercept()`
7. `testCancellationSIGTERMSequence()`
8. `testRepeatedCancellationIdempotency()`
9. `testClarificationPromptParsing()`
10. `testClarificationVoiceAnswerRouting()`
11. `testConfirmationPromptParsing()`
12. `testConfirmationApprovalRouting()`
13. `testStaleCallbackUUIDRejection()`
14. `testNewTaskOverridesActiveTask()`
15. `testBackgroundExecutionWhenPanelHidden()`
16. `testPanelReSummonBindsActiveTask()`
17. `testTTSFallbackOnPrimaryFailure()`
18. `testSequentialMultiTaskExecution()`
19. `testLongRunningTaskTimeoutHandling()`
20. `testApplicationShutdownCancelsActiveProcesses()`

---

## 21. FILE-BY-FILE CHANGE PLAN

### New Files to Create:
- `RogerCore/Tasks/TaskSession.swift`
- `RogerCore/Tasks/TaskSnapshot.swift`
- `RogerCore/Tasks/TaskState.swift`
- `RogerCore/Tasks/TaskEvent.swift`
- `RogerCore/Tasks/TaskManager.swift`
- `RogerCore/Tasks/IntentRouter.swift`
- `RogerCore/Tasks/AcknowledgementEngine.swift`
- `RogerCore/Hermes/HermesStreamParser.swift`
- `Tests/ConversationalAgentTests.swift`

### Existing Files to Modify:
- `RogerCore/Hermes/HermesTransport.swift` (Add stream protocol method)
- `RogerCore/Hermes/HermesCLITransport.swift` (Implement `AsyncStream` reading)
- `RogerCore/Hermes/HermesService.swift` (Integrate task streaming)
- `Core/AppState.swift` (Expose active `TaskSnapshot` binding)
- `UI/PanelManager.swift` (Decouple window lifecycle from task lifecycle)
- `UI/Views/PanelContentView.swift` (Bind UI to `TaskSnapshot`)

---

## 22. RISKS & TRADEOFFS

1. **CLI Output Parsing Fragility**: If Hermes CLI changes text output formatting, line parsing could miss progress markers. *Mitigation*: Fall back gracefully to generic `.working` state if specific markers are missing.
2. **Speech Recognition Collisions**: Listening while TTS speaks status could pick up speaker output. *Mitigation*: Mute mic input or apply audio ducking during active TTS speech.

---

## 23. FUTURE COMPATIBILITY

- **Multi-Task Queuing**: The `TaskSession` model uses unique UUIDs, allowing `TaskManager` to manage an array `[TaskSession]` in future v2 releases without breaking changes.
- **Tool Approval UI**: State machine `.waitingForConfirmation` directly supports future graphical permission popups for sensitive file or system actions.

---

## 24. QUESTIONS / UNKNOWNS

- *Verification Needed*: Confirm exact stdout/stderr buffer behavior when `hermes chat` runs with unbuffered output pipes.

---

## 25. FINAL IMPLEMENTATION CHECKLIST

- [ ] Verify `HermesCLITransport` non-blocking pipe streaming.
- [ ] Implement `TaskSession` and `TaskState` data structures.
- [ ] Implement `TaskManager` state machine transitions.
- [ ] Implement `IntentRouter` utterance classification.
- [ ] Wire immediate acknowledgement engine to `SpeechOutputService`.
- [ ] Wire status query interception.
- [ ] Validate panel hiding / background execution.
- [ ] Pass all 20 automated unit and integration tests.

---

## IMPLEMENTATION READINESS

- **Status**: **READY FOR IMPLEMENTATION**
- **What Must Be Verified Before Execution**: Confirm `hermes` CLI path and pipe buffer behavior.
- **Assumptions That Must NOT Be Made**: Do not assume `hermes` CLI outputs structured JSON by default; parser must handle standard text stream gracefully.
- **Recommended Implementation Order**: Phase A → Phase B → Phase C → Phase D → Phase E → Phase F.
