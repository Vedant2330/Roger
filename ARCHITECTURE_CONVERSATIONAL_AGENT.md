# ROGER — CONVERSATIONAL AGENT LAYER
# ARCHITECTURE & IMPLEMENTATION PLAN — REVISION 1

**Version:** 1.1.0 (Revision 1)  
**Target Engine:** Hermes CLI (`hermes chat`)  
**Platform:** macOS 14.0+ (Swift 5.9 / SwiftUI)  
**Status:** Architecture Blueprint (Planning Only — Zero Code Modifications Performed)  
**Readiness Assessment:** **PHASE 0 COMPLETED — READY FOR PHASE A** (Empirical Hermes CLI Audit Complete — Refer to ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md)

---

## 1. REVISION SUMMARY

Revision 1 incorporates critical architectural refinements to transform Roger into an asynchronous, non-blocking Conversational Agent Layer without altering Hermes internals or destabilizing existing safety mechanisms:

1. **Phase 0 Empirical Hermes CLI Verification**: Added a mandatory pre-implementation audit phase to observe actual Hermes CLI output formatting, process buffering, and stream behavior before building parser abstractions.
2. **Non-Blocking Immediate Acknowledgement**: Decoupled voice acknowledgement from Hermes execution. When a user finishes speaking, Hermes begins work immediately in parallel with acknowledgement TTS. Acknowledgement failures or TTS delays never block task execution.
3. **Tri-Partite Prompt Classification**: Explicitly separated **Hermes Clarifications** (conversational questions), **Hermes Confirmations** (approval for actions), and **macOS System Permissions** (OS accessibility/disk prompts requiring system Settings integration).
4. **Conversational Interruption Model**: Enabled microphone listening during active background tasks for local intent classification. Status queries (*"What's the status?"*) are answered locally from `TaskSnapshot` without cancelling or querying Hermes.
5. **Truthful Progress Fallback**: Defined strict fallback rules when Hermes provides unstructured or no intermediate output. Roger reports elapsed time and generic status; progress percentages are **never** fabricated.
6. **Preserved Safety Guarantees**: Retained `currentGenerationId` UUID protection for TTS/Voice, `TaskSession` UUID protection for task state, scoped process-group SIGTERM/SIGKILL, and global hotkey semantics.

---

## 2. EMPIRICAL HERMES CLI VERIFICATION PLAN (PHASE 0)

### 2.1 Rationale
Before constructing `HermesStreamParser` or assuming specific line markers (e.g. `[PROGRESS]`), the implementer must execute an empirical audit of the installed `hermes` CLI executable to discover its exact output characteristics.

### 2.2 Empirical Audit Protocol
The implementer will run test commands against `hermes chat` and record observations across 14 dimensions:

```bash
# Example audit invocations
hermes chat -q "What is 2 + 2?" --quiet --source roger
hermes chat -q "Organize my Downloads folder" --quiet --source roger
hermes chat -q "Delete duplicate files in /tmp" --quiet --source roger --resume <sessionId>
```

#### Verification Checklist:
1. **stdout Output Format**: Does output arrive as plain unformatted text, Markdown, or JSON?
2. **stderr Output Format**: Is `session_id: <id>` printed to `stderr` immediately upon launch or upon exit?
3. **Buffering Behavior**: Is stdout line-buffered (flushed per line) or block-buffered until process termination?
4. **Intermediate Reasoning**: Does Hermes output step-by-step thinking or tool execution logs to stdout/stderr while running?
5. **Clarification Prompts**: How does Hermes phrase questions when requiring user clarification? Are there explicit delimiters or standard question marks?
6. **Confirmation Requests**: How does Hermes prompt for approval before destructive tool execution?
7. **Exit Status**: What exit codes are returned on success (`0`), user cancellation (`130`/`143`), or fatal errors?
8. **Session Resume (`--resume <id>`)**: How does `hermes chat --resume <sessionId> -q "<reply>"` behave? Does it retain prior context seamlessly?
9. **Process Lifetime**: What is the typical process startup latency and execution duration for trivial vs tool-heavy tasks?
10. **Error Emissions**: How are runtime errors (e.g., missing API key, network failure) formatted on stdout/stderr?
11. **OS Permission Triggers**: What occurs when Hermes tools attempt actions requiring macOS Full Disk Access or Automation permissions? Does the process block, exit with error, or trigger an OS dialog?
12. **Signal Handling**: How does `hermes` respond to SIGTERM vs SIGKILL sent to its process group (`-PID`)?
13. **Environment Variables**: Are specific flags or env vars available to force unbuffered output streaming?
14. **Output Volume**: What is the maximum character output expected per turn?

### 2.3 Empirical Findings Integration
If Phase 0 reveals that Hermes outputs **no structured intermediate markers**, the system automatically adopts the **No Structured Progress Fallback** (Section 11).

---

## 3. CURRENT ARCHITECTURE AUDIT & PRESERVED PROTECTIONS

### 3.1 Existing Component Audit
- **`AppState` (`Core/AppState.swift`)**: MainActor `@Observable` single state container.
- **`HermesService` (`Hermes/HermesService.swift`)**: Manages `activeTask`, `currentGenerationId` (UUID), and `currentSessionId`.
- **`HermesCLITransport` (`Hermes/HermesCLITransport.swift`)**: Spawns `Process`, manages SIGTERM/SIGKILL process-group cancellation via `-pid`.
- **`SpeechManager` (`Services/SpeechManager.swift`)**: SFSpeechRecognizer + AVAudioEngine with 1.4s silence timer and `activeGenerationId` protection.
- **`SpeechOutputService` (`Services/SpeechOutputService.swift`)**: ElevenLabs primary TTS + Apple AVSpeechSynthesizer fallback, protected by `activeGenerationId`.

### 3.2 Preserved Safety Guarantees (Non-Negotiable)
The new Conversational Agent Layer **must preserve**:
1. **`currentGenerationId` (UUID) Protection**: Protects voice recognition sessions and TTS audio playback from stale callbacks.
2. **`TaskSession` (UUID) Protection**: Protects task state machine transitions from cross-task corruption.
3. **Scoped Process Group Termination**: Process cancellation targets **only** Roger-owned child process groups (`kill(-pid, SIGTERM)` / `kill(-pid, SIGKILL)`). `killall hermes` or `pkill` remains strictly forbidden.
4. **Idempotent Cancellation**: Repeated cancel calls are safe and non-crashing.
5. **Automatic TTS Fallback**: Primary ElevenLabs failure seamlessly falls back to Apple TTS without stopping background tasks.
6. **Global Hotkey (⌥ Space)**: Preserved with non-activating panel toggle semantics.

---

## 4. REVISED CONCURRENCY MODEL (NON-BLOCKING ACKNOWLEDGEMENT)

### 4.1 Parallel Execution Flow
Acknowledgement TTS and Hermes CLI process launch occur **concurrently** upon query submission. Acknowledgement is non-blocking feedback.

```
USER FINISHES SPEAKING
        │
        ▼
  CREATE TASK SESSION (UUID)
        │
        ├─────────────────────────────────────────┐
        │ [Task Thread / TaskManager]             │ [Voice Thread / TTS]
        ▼                                         ▼
START HERMES IMMEDIATELY                    START ACKNOWLEDGEMENT TTS
        │                                         │
  State = .working                          "On it, sir. Organizing..."
        │                                         │
  Hermes runs in background                 TTS completes / fails silently
        │                                         │
        └────────────────────┬────────────────────┘
                             │
                             ▼
               Hermes continues execution
```

### 4.2 Concurrency Rules
1. **Zero Delay for Hermes**: `HermesService.sendRequest()` / streaming process launch is dispatched immediately on a background task without awaiting TTS completion.
2. **Isolated TTS Failures**: If ElevenLabs or Apple TTS fails, hangs, or is muted, the Hermes task executes unaffected.
3. **Stale ACK Suppression**: If Hermes completes *before* acknowledgement TTS finishes (ultra-fast task), acknowledgement TTS is immediately cancelled to avoid speaking outdated acknowledgements.

---

## 5. COMPONENT RESPONSIBILITIES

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

- **`TaskManager`**: Coordinates active task state, handles non-blocking execution, updates `TaskSnapshot`, intercepts local status queries.
- **`IntentRouter`**: Classifies utterances during active tasks into local status queries, cancellations, clarifications, confirmations, or new tasks.
- **`AcknowledgementEngine`**: Generates instant conversational speech text without blocking task launch.
- **`HermesStreamParser`**: Reads `stdout`/`stderr` asynchronously and emits normalized `TaskEvent` objects.

---

## 6. REVISED TASK STATE MACHINE

### 6.1 State Diagram
```
                     ┌──────────────┐
                     │     IDLE     │
                     └──────┬───────┘
                            │ User Submit Query
                            ▼
                     ┌──────────────┐
                     │   WORKING    │ ◄─── (Hermes Launches Immediately;
                     └──────┬───────┘      ACK TTS runs in parallel)
                            │
       ┌────────────────────┼────────────────────┬────────────────────┐
       │ Hermes Prompt      │ Confirmation       │ OS Permission      │ Task Finishes /
       │ Detected           │ Requested          │ Required           │ Cancelled / Error
       ▼                    ▼                    ▼                    ▼
┌──────────────┐    ┌──────────────┐    ┌──────────────┐    ┌──────────────────────────┐
│ WAITING_FOR_ │    │ WAITING_FOR_ │    │ WAITING_FOR_ │    │ COMPLETED / FAILED /     │
│CLARIFICATION │    │ CONFIRMATION │    │  PERMISSION  │    │ CANCELLED                │
└──────┬───────┘    └──────┬───────┘    └──────┬───────┘    └────────────┬─────────────┘
       │                    │                    │                       │
       │ User Answer        │ User Approval      │ User Grants OS        │ Reset
       │ (--resume)         │ (--resume)         │ Permission            │
       └────────────────────┴────────────────────┴───────────────────────┼──────────────┐
                                                                         ▼              │
                                                                  ┌──────────────┐      │
                                                                  │     IDLE     │◄─────┘
                                                                  └──────────────┘
```

### 6.2 State Transition Table

| Current State | Trigger Event | Target State | Execution Behavior |
| :--- | :--- | :--- | :--- |
| `idle` | `.submitQuery(text)` | `working` | Launch Hermes process immediately on background task + fire ACK TTS concurrently. |
| `working` | `.event(.clarification(question))` | `waitingForClarification` | Speak prompt via TTS; arm `SpeechManager` for user voice answer. |
| `working` | `.event(.confirmation(prompt))` | `waitingForConfirmation` | Surface prompt UI; arm `SpeechManager` for approve/deny voice reply. |
| `working` | `.event(.permissionRequired(osScope))`| `waitingForPermission` | Surface OS permission card with button to open System Settings. |
| `working` | `.event(.completed(result))` | `completed` | Speak completion summary (if enabled); store final output in snapshot. |
| `working` | `.event(.failed(error))` | `failed` | Speak error message; update snapshot with error details. |
| Any Active State| `.userCancel` / `.emergencyStop` | `cancelled` | Send SIGTERM/SIGKILL to process group `-PID`; stop TTS & listening immediately. |
| `waitingForClarification`| `.userReply(text)` | `working` | Resume Hermes session (`--resume <id> -q <text>`). |
| `waitingForConfirmation` | `.userChoice(approved)` | `working` | Resume Hermes session (`--resume <id> -q <yes/no>`). |
| `waitingForPermission`  | `.permissionGranted` | `working` | Retry or resume Hermes task. |
| `waitingForPermission`  | `.permissionDenied` | `failed` | Terminate task with explicit permission failure message. |

---

## 7. CONVERSATIONAL INTERRUPTION & INTENT ROUTING RULES

### 7.1 Utterance Classification (`IntentRouter`)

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

### 7.2 Interruption Decision Rules
While Hermes is in state `.working`, the user can press `⌥ Space` or speak:

1. **Status Query** (*"What's the status?"*, *"What are you working on?"*):
   - **Handling**: Intercepted 100% locally by `TaskManager`.
   - **Hermes Impact**: Zero. Hermes process is **NOT** cancelled, **NOT** paused, and **NOT** queried.
   - **Response**: Roger speaks `TaskSnapshot` summary (e.g., *"Still working, sir. Hermes has been processing your screenshots for 24 seconds."*).
2. **Cancellation** (*"Stop"*, *"Cancel"*, *"Emergency stop"*):
   - **Handling**: Local cancellation. `TaskManager` sends SIGTERM/SIGKILL to the active Hermes process group `-PID` and stops TTS.
3. **Follow-Up Command / Modification** (*"Actually, also organize the videos"*):
   - **V1 Deterministic Policy**: One active Hermes task at a time. A structural command modification cleanly cancels the active task and starts a fresh Hermes task with the updated combined query.

---

## 8. HERMES INTEGRATION STRATEGY & STREAM PARSER

### 8.1 Async Pipe Streaming (`HermesCLITransport`)
`HermesCLITransport` uses non-blocking `FileHandle.bytes` or pipe readability handlers to stream output chunks in real time:

```swift
public protocol HermesTransport: Sendable {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse
    func streamRequest(_ query: String, sessionId: String?) -> AsyncThrowingStream<HermesStreamEvent, Error>
    func cancelCurrentRequest() async
    func checkAvailability() async -> Bool
}
```

### 8.2 Stream Parsing Strategy (`HermesStreamParser`)
Line-by-line parsing evaluates incoming text:
- `stderr` line matching `session_id: <id>` → Emits `TaskEvent.sessionAssigned(sessionId)`.
- `stdout` line matching empirical progress patterns → Emits `TaskEvent.progress(activity)`.
- `stdout` line matching question/clarification markers → Emits `TaskEvent.clarificationRequested(question)`.
- `stdout` final text output on process exit code `0` → Emits `TaskEvent.completed(response)`.

---

## 9. REVISED EVENT MODEL & ORIGIN MAPPING

```swift
public enum TaskEvent: Sendable {
    case processStarted
    case sessionAssigned(sessionId: String)
    case progress(activity: String)
    case clarificationRequested(prompt: String)
    case confirmationRequested(prompt: String)
    case permissionRequired(scope: OSPermissionScope)
    case rawOutput(text: String)
    case completed(response: String)
    case failed(error: String)
    case processExited(exitCode: Int32)
}

public enum OSPermissionScope: String, Sendable, Codable {
    case fullDiskAccess
    case desktopFolder
    case documentsFolder
    case accessibility
    case automation
}
```

### Event Origin Mapping:
- **`processStarted`**: Originated by `HermesCLITransport` upon `process.run()`.
- **`sessionAssigned`**: Derived by `HermesStreamParser` from `stderr` output `session_id: <id>`.
- **`progress` / `rawOutput`**: Derived by `HermesStreamParser` from `stdout` lines.
- **`clarificationRequested` / `confirmationRequested`**: Derived by `HermesStreamParser` from Hermes prompts.
- **`permissionRequired`**: Detected by `TaskManager` or `HermesStreamParser` when OS permission errors occur.
- **`completed` / `failed` / `processExited`**: Originated by `HermesCLITransport` upon process exit handler.

---

## 10. CLARIFICATION VS CONFIRMATION VS PERMISSION ARCHITECTURE

### 10.1 Architectural Comparison

| Category | Trigger Source | Action / Surface | User Interaction | Resume Mechanism |
| :--- | :--- | :--- | :--- | :--- |
| **Hermes Clarification** | Hermes stdout question (e.g. *"Which folder?"*) | Speaks prompt; highlights mic ring | Speaks voice answer | `hermes chat --resume <sessionId> -q "<answer>"` |
| **Hermes Confirmation** | Hermes stdout prompt (e.g. *"Delete 12 files?"*) | Surfaces Allow/Cancel prompt card | Speaks/clicks "Yes" or "No" | `hermes chat --resume <sessionId> -q "yes"` |
| **macOS Permission** | OS System Error / FDA denial | Surfaces System Permission card | Clicks "Open System Settings" | Re-evaluates permission & retries task |

---

## 11. STATUS RESOLUTION & "NO STRUCTURED PROGRESS" FALLBACK RULES

### 11.1 Truthful Fallback Protocol
If Phase 0 empirical testing shows that Hermes CLI does **not** emit structured line-by-line progress markers:

1. **`TaskSnapshot` Properties**:
   - `state` = `.working`
   - `elapsedTime` = `Date().timeIntervalSince(startedAt)`
   - `activitySummary` = `"Processing request..."` (or last known high-level status)
2. **Local Voice Status Output**:
   - When asked *"What's the status?"*, Roger inspects `elapsedTime` and speaks:  
     *"Still working, sir. Hermes has been processing your request for \(Int(elapsedTime)) seconds."*
3. **Strict Ban on Fabricated Progress**:
   - Fabricating percentage progress indicators (e.g., *"65% complete"*) is **strictly prohibited**.

---

## 12. BACKGROUND TASK & RE-SUMMON BEHAVIOR

### 12.1 Panel Visibility Independence
- Hiding the floating NSPanel (`Esc` or `⌥ Space`) updates `AppState.panelVisibility` to `.hidden`.
- `TaskManager`, `HermesService`, and child `Process` instances continue execution in the background uninterrupted.

### 12.2 Re-Summon Binding
When the user presses `⌥ Space` to re-summon Roger while a background task is active:
- **If `.working`**: Displays subtle activity indicator and elapsed time with `[ Stop Work ]`.
- **If `.waitingForClarification` / `.waitingForConfirmation`**: Immediately displays the active prompt card and arms `SpeechManager` for user input.
- **If `.completed`**: Displays final result card with copy / TTS action buttons.

---

## 13. UPDATED SECURITY, PRIVACY & CANCELLATION MODEL

### 13.1 Scoped Cancellation Rules
- Emergency Stop or user cancellation invokes `HermesCLITransport.cancelCurrentRequest()`.
- Cancellation is scoped strictly to the active Roger-owned process group:
  1. `proc.terminate()`
  2. `kill(-pid, SIGTERM)` & `kill(pid, SIGTERM)`
  3. 200ms grace period Task.sleep
  4. If process is still running: `kill(-pid, SIGKILL)` & `kill(pid, SIGKILL)`
- **Zero Global Process Terminations**: `killall hermes` or `pkill` is never used.

---

## 14. UI CONTRACT FOR THE CONVERSATIONAL LAYER

`PanelContentView` binds to `TaskManager.activeSnapshot` without redesigning Roger's approved visual identity:

- **`working` State**: Top header shows status dot; main view shows activity indicator, elapsed time, activity summary, and `[ Stop Work ]` button.
- **`waitingForClarification` State**: Main view shows Hermes question, mic ring active, and text fallback option.
- **`waitingForConfirmation` State**: Main view shows confirmation question with `[ Allow ]` and `[ Cancel ]` buttons.
- **`waitingForPermission` State**: Main view shows OS permission explanation with `[ Open System Settings ]` button.
- **`completed` State**: Main view displays final result text with `[ Read Aloud ]`, `[ Copy ]`, and `[ Ask Again ]`.

---

## 15. VOICE INTERACTION CONTRACT

1. **Non-Blocking Acknowledgement**: Spoken immediately on task submission concurrently with background task launch.
2. **Local Status Interruption**: Intercepts status queries locally without stopping Hermes.
3. **Turn-Taking**: Prompts in `waitingForClarification` automatically arm `SpeechManager` listening upon TTS completion.
4. **No Excessive Voice Output**: Progress updates are silent in UI; voice is reserved for acknowledgements, prompts, completions, and user-initiated status queries.

---

## 16. FAILURE HANDLING

| Failure Mode | Detection | System Recovery |
| :--- | :--- | :--- |
| Hermes process crash | Non-zero exit code | Transition to `.failed`, display error card, speak failure summary. |
| ElevenLabs TTS failure | Network/API error | Automatically fall back to local `AppleSpeechProvider`. |
| Mic permission denied | `AVCaptureDevice` denied | Display permission card with fallback to Type Mode. |
| Stale callback emission | UUID mismatch check | Silently discard event; task state preserved. |
| Session resume failure | Hermes CLI error on `--resume` | Reset session ID and offer fresh execution. |

---

## 17. UPDATED TESTING STRATEGY (30 EXPLICIT SCENARIOS)

The test target must implement automated tests for all 30 scenarios:

1. `testTaskStartsImmediatelyWithoutWaitingForTTS()`
2. `testElevenLabsAcknowledgementSuccess()`
3. `testElevenLabsAcknowledgementFailureAppleFallback()`
4. `testAcknowledgementFailureDoesNotCancelHermes()`
5. `testStatusQueryWhileHermesIsWorking()`
6. `testMultipleStatusQueriesWhileHermesContinues()`
7. `testStopCommandWhileHermesIsWorking()`
8. `testRepeatedStopCommandsAreIdempotent()`
9. `testClarificationPromptDetection()`
10. `testClarificationAnswerResumesCorrectSession()`
11. `testConfirmationPromptDetection()`
12. `testConfirmationApprovalResumesCorrectSession()`
13. `testConfirmationRejectionHandling()`
14. `testPermissionRequiredStateTransition()`
15. `testPermissionGrantedRecovery()`
16. `testPermissionDeniedRecovery()`
17. `testPanelHiddenWhileHermesContinues()`
18. `testPanelReopenedWhileHermesIsWorking()`
19. `testOldHermesOutputCannotMutateNewTaskSession()`
20. `testNewTaskOverrideCancelsActiveTask()`
21. `testHermesProducesNoIntermediateOutputFallback()`
22. `testHermesProducesUnstructuredIntermediateOutput()`
23. `testHermesProcessExitsUnexpectedly()`
24. `testHermesSessionResume()`
25. `testEmergencyStopTerminatesCorrectProcessGroupOnly()`
26. `testApplicationShutdownCancelsChildProcessesSafely()`
27. `testSequentialConversationalTasks()`
28. `testVoiceToStatusToVoiceToCompletionFlow()`
29. `testVoiceClarificationToResumeToCompletionFlow()`
30. `testEndToEndConversationalLifecycle()`

---

## 18. UPDATED PHASE PLAN

```
┌──────────┐    ┌──────────┐    ┌──────────┐    ┌──────────┐    ┌──────────┐    ┌──────────┐    ┌──────────┐
│ PHASE 0  │───►│ PHASE A  │───►│ PHASE B  │───►│ PHASE C  │───►│ PHASE D  │───►│ PHASE E  │───►│ PHASE F  │
└──────────┘    └──────────┘    └──────────┘    └──────────┘    └──────────┘    └──────────┘    └──────────┘
  Empirical       Task Data       Async Pipe     TaskManager     IntentRouter    Clarify /       UI & Voice
  Hermes Audit    Models          Streaming      Engine          & ACK Engine    Permission      Integration
```

- **PHASE 0 (MANDATORY PREREQUISITE)**: Conduct empirical audit of `hermes chat` CLI stdout/stderr/buffering. Record exact output formats before writing parser code.
- **PHASE A**: Implement `TaskSession`, `TaskSnapshot`, `TaskState`, `TaskEvent` models in `RogerCore`.
- **PHASE B**: Implement verified asynchronous `AsyncStream` pipe reading in `HermesCLITransport` & `HermesStreamParser`.
- **PHASE C**: Implement non-blocking `TaskManager` state engine and dual-UUID protections.
- **PHASE D**: Implement `IntentRouter` and parallel `AcknowledgementEngine`.
- **PHASE E**: Implement Clarification, Confirmation, and OS Permission routing.
- **PHASE F**: Wire `TaskManager` into `AppState`, `PanelContentView`, and `AppDelegate`.
- **PHASE G**: Execute 30-scenario regression test suite.

---

## 19. FILE-BY-FILE CHANGE PLAN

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
- `RogerCore/Hermes/HermesTransport.swift` (Add stream method protocol)
- `RogerCore/Hermes/HermesCLITransport.swift` (Implement `AsyncStream` reading)
- `RogerCore/Hermes/HermesService.swift` (Integrate task streaming)
- `Core/AppState.swift` (Expose `TaskSnapshot` binding)
- `UI/PanelManager.swift` (Decouple window lifecycle from task engine)
- `UI/Views/PanelContentView.swift` (Bind UI controls to `TaskSnapshot`)

---

## 20. RISKS & TRADEOFFS

1. **Unbuffered CLI Output Dependency**: If Hermes CLI blocks stdout until completion, line streaming will behave as batch completion. *Mitigation*: Handled gracefully by Phase 0 empirical audit and truthfulness fallback rules.
2. **Audio Feedback Loop**: Listening during status output could capture speaker audio. *Mitigation*: Duck audio input during active TTS playback.

---

## 21. FUTURE COMPATIBILITY

- **Multi-Task Queuing**: Unique `TaskSession` UUIDs enable future `[TaskSession]` queue management without breaking changes.
- **Tool Confirmation UI**: `waitingForConfirmation` state natively supports future graphical approval dialogs.

---

## 22. QUESTIONS / UNKNOWNS

- *Phase 0 Dependency*: Final parser regex patterns are blocked until Phase 0 empirical audit data is collected.

---

## 23. FINAL IMPLEMENTATION READINESS CHECKLIST

- [x] Execute Phase 0 empirical audit of `hermes chat` CLI (COMPLETED — see ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md).
- [ ] Implement `TaskSession` and `TaskState` models.
- [ ] Implement non-blocking `TaskManager` engine.
- [ ] Implement `IntentRouter` local status interception.
- [ ] Wire parallel `AcknowledgementEngine` (non-blocking).
- [ ] Wire Clarification, Confirmation, and OS Permission routing.
- [ ] Pass all 30 automated test scenarios.

---

## IMPLEMENTATION READINESS

- **Status**: **PHASE 0 COMPLETED — READY FOR PHASE A**
- **What Must Be Verified Before Execution**: Phase 0 empirical audit complete. Implementer can proceed directly to Phase A (Task data models).
- **Assumptions That Must NOT Be Made**: Do NOT assume Hermes emits specific progress syntax or line-buffered output; follow empirical findings in ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md.
- **Recommended Implementation Order**: Phase A → Phase B → Phase C → Phase D → Phase E → Phase F → Phase G.
