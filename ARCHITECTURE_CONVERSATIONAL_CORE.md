# ROGER — REVISED ARCHITECTURE SPECIFICATION
## CONVERSATIONAL TURN OWNERSHIP, CONTEXT ENGINE, AND EVOLUTIONARY ROADMAP

**Role**: Senior Systems & Software Architect  
**Project**: Roger (Native macOS Voice-First AI Assistant)  
**Target Codebase**: `/Volumes/Vedant/vedantsecondary/Projects/Roger`  
**Date**: 2026-08-19  
**Status**: APPROVED ARCHITECTURAL SPECIFICATION — PRE-IMPLEMENTATION (ZERO CODE MODIFICATION)

---

# 1. EXECUTIVE VERDICT

### Architectural Assessment:
The foundational execution and voice infrastructure implemented across Phases A–F.2 (`TaskManager`, `HermesCLITransport`, `KokoroSpeechProvider`, `SpeechOutputService`, `InteractionClassifier`) is sound, highly performant, and stable. 

However, the previous conversational routing model suffered from **router inflation** and **naïve utterance classification**—treating any unrecognized string as a new task dispatch to Hermes. This caused conversational utterances like `"Great Roger"` or `"Thanks"` to be misrouted as autonomous execution requests.

### Key Architectural Corrections Applied:
1. **Unified Decision Ownership**: Eliminated competing routers. `ConversationalEngine` (operating inside `ConversationController`) becomes the **single authoritative owner** of turn decisions. `IntentRouter` remains a fast deterministic pattern-matching helper. `TaskManager` remains the sole owner of active task execution lifecycles.
2. **Decoupled Conversational Routing (`TurnOutcome`) from Execution (`TaskState`)**: Introduced `TurnOutcome` to model conversational resolution without mutating domain execution models.
3. **Strict 11-Tier Turn Ownership Hierarchy**: Enforces a deterministic priority pipeline. Input with low confidence or general conversational intent is **never** automatically dispatched to Hermes.
4. **Referent Resolution Before Executor Selection**: Contextual follow-ups (resolving `"it"`, `"that"`, `"them"`) are processed in two distinct stages: *Context Resolution* followed by *Executor Selection*. A follow-up does not blindly trigger a Hermes session resume.
5. **Clean Response Composition**: `ResponseComposer` transforms raw execution results into Roger's first-person conversational voice (`RogerResponse`) *before* passing output to `SpeechOutputService` (audio synthesis) and the SwiftUI layer (visual display).

---

# 2. REVISED SYSTEM ARCHITECTURE (PHASE G–N VISION)

```
                                    ┌────────────────────────┐
                                    │       USER INPUT       │
                                    │ (Voice STT / Keyboard) │
                                    └───────────┬────────────┘
                                                │
                                                ▼
                                    ┌────────────────────────┐
                                    │ ConversationController │
                                    └───────────┬────────────┘
                                                │
                                                ▼
┌─────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                     CONVERSATIONAL ENGINE                                       │
│                                                                                                 │
│   ┌──────────────────────────┐   ┌──────────────────────────────┐   ┌───────────────────────┐   │
│   │      ContextManager      │◄──┤ Turn Ownership Resolver      │──►│     ActionPolicy      │   │
│   │(Live Turn & Task Context)│   │(11-Tier Priority Evaluation) │   │(Deterministic Security)   │
│   └──────────────────────────┘   └──────────────┬───────────────┘   └───────────────────────┘   │
│                                                 │                                               │
│                                                 ▼                                               │
│                                  ┌──────────────────────────────┐                               │
│                                  │        IntentRouter          │                               │
│                                  │ (Deterministic Pattern Match)│                               │
│                                  └──────────────┬───────────────┘                               │
└─────────────────────────────────────────────────┼───────────────────────────────────────────────┘
                                                  │
                                             TurnOutcome
                                                  │
       ┌────────────────────────┬─────────────────┼─────────────────┬────────────────────────┐
       │ (Social / General)     │ (Resume/Answer) │ (Task Request)  │ (Local Direct Action)  │ (Visual Query)
       ▼                        ▼                 ▼                 ▼                        ▼
┌──────────────┐        ┌────────────────────────────┐    ┌──────────────────┐     ┌──────────────────┐
│  OmniRoute   │        │        TaskManager         │    │  ComputerAction  │     │PerceptionService │
│ (Model-      │        │   (Active Task Session)    │    │      Engine      │     │(On-demand Screen)│
│ Agnostic Gateway)     └─────────────┬──────────────┘    └────────┬─────────┘     └─────────┬────────┘
└──────┬───────┘                      │                            │                         │
       │                              ▼                            │                         │
       │                    ┌──────────────────┐                   │                         │
       │                    │  HermesService   │                   │                         │
       │                    │ (Hermes CLI Proc)│                   │                         │
       │                    └─────────┬────────┘                   │                         │
       │                              │                            │                         │
       └──────────────────────────────┴───────────┬────────────────┴─────────────────────────┘
                                                  │
                                       Execution Result / Text
                                                  │
                                                  ▼
                                    ┌────────────────────────────┐
                                    │      ResponseComposer      │
                                    │(First-Person RogerResponse)│
                                    └─────────────┬──────────────┘
                                                  │
                                                  ▼
                                    ┌────────────────────────────┐
                                    │    SpeechOutputService     │
                                    │  (Kokoro Primary → Apple)  │
                                    └────────────────────────────┘
```

---

# 3. SUBSYSTEM RESPONSIBILITY MATRIX

| Subsystem | Primary Responsibility | MUST NOT Do | Inputs | Outputs | Owner |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`ConversationController`** | Application orchestration boundary and view-state coordinator. | Parse raw stdio or manage background child process lifecycles. | User Input, UI Events | UI updates, Spoken output | App / `AppDelegate` |
| **`ConversationalEngine`** | Single authoritative owner of turn decisions, turn ownership, and routing. | Execute shell processes or invoke TTS audio directly. | Cleaned Text, Context, TaskSnapshot | `TurnOutcome` decision | `ConversationController` |
| **`IntentRouter`** | Fast, deterministic pattern/keyword matching helper. | Make state machine transitions or dispatch tasks independently. | Text string | `ConversationIntent` proposal | `ConversationalEngine` |
| **`ContextManager`** | Tracks live turn context, active task state, and short-term dialog referents. | Persist permanent user profiles across app launches. | Turn Events, Task Snapshots | `ConversationalContext` | `ConversationalEngine` |
| **`TaskManager`** | Single owner of active and background execution task lifecycles. | Interpret natural conversational intent or synthesize voice. | Task requests, Resume inputs | `TaskSnapshot`, `TaskEvent` stream | `AppDelegate` |
| **`HermesService`** | Thread-safe manager wrapping the CLI child process pool. | Own task domain models or drive UI state. | Task Command, Session ID | `HermesTransportEvent` stream | `TaskManager` |
| **`HermesCLITransport`** | Subprocess management, stdio piping, process-group signal termination. | Parse domain logic or format user responses. | CLI flags, string query | Raw stdout, stderr, exit code | `HermesService` |
| **`ResponseComposer`** | Formats execution results into Roger's natural first-person conversational voice. | Execute tools, modify state, or call TTS directly. | Execution Result, Context | `RogerResponse` contract | `ConversationController` |
| **`SpeechOutputService`** | TTS audio synthesis orchestrator (Kokoro Primary → Apple Fallback). | Interpret text semantics or decide *when* Roger speaks. | Cleaned Text String | Audio Playback, Callback | `PanelContentView` / Controller |
| **`ActionPolicy`** *(Phase I)* | Deterministic security and risk policy engine (ALLOW / CONFIRM / DENY). | Rely on LLMs or probabilistic logic to decide safety. | Proposed Action, System Access | `PolicyDecision` | `ConversationalEngine` |
| **`ComputerActionEngine`** *(Phase J)* | Local macOS system automation (Accessibility, AppleScript, Shortcuts). | Decide if an action is safe or user-intended. | Action Spec | Execution Status + Verification | `ConversationalEngine` |
| **`PerceptionService`** *(Phase K)* | On-demand screen capture and visual evidence extraction. | Conduct background surveillance or record screen continuously. | Capture Trigger | `ScreenObservation` | `ConversationalEngine` |
| **`OmniRoute`** *(Phase L)* | Model-agnostic LLM gateway for general non-task dialogue. | Execute system actions or bypass `ActionPolicy`. | Structured Prompt | LLM Response | `ConversationalEngine` |
| **`MemoryStore`** *(Phase M)* | Persistent local storage for user preferences and facts. | Make real-time turn routing decisions. | Key-Value / Schema updates | User Profile / Retained Context | `ConversationalEngine` |

---

# 4. TURN OWNERSHIP MODEL

The Turn Ownership Engine evaluates every incoming utterance against live context to answer: **"WHO OR WHAT OWNS THIS NEW USER UTTERANCE?"**

### Priority Evaluation Matrix

When user input $U$ arrives at `ConversationalEngine`:

```
Input Utterance U
  │
  ├─► Priority 1: Emergency Control Override / Cancellation
  │   └── Matches "stop", "cancel", "emergency stop", "shut up"
  │       └──► Outcome: .cancellation ──► Halt TTS, Cancel Task, Transition Idle
  │
  ├─► Priority 2: Pending Interaction — Clarification Answer
  │   └── Active TaskState == .waitingForClarification
  │       └──► Outcome: .clarificationAnswer(text: U) ──► Resume Task with U
  │
  ├─► Priority 3: Pending Interaction — Confirmation Answer
  │   └── Active TaskState == .waitingForConfirmation
  │       └──► Outcome: .confirmationAnswer(approved: Bool) ──► Resume or Cancel Task
  │
  ├─► Priority 4: Pending Interaction — Permission Retry/Cancel
  │   └── Active TaskState == .waitingForPermission
  │       └──► Outcome: .permissionAnswer(retry: Bool) ──► Retry or Cancel Task
  │
  ├─► Priority 5: Local Status Query
  │   └── Matches "what's the status?", "are you still working?"
  │       └──► Outcome: .statusResponse ──► Read TaskSnapshot locally (NO Hermes call)
  │
  ├─► Priority 6: Social / Conversational Acknowledgement
  │   └── Matches "great roger", "thanks", "cool", "got it", "awesome", "okay"
  │       └──► Outcome: .socialAcknowledgement ──► Speak local conversational response
  │
  ├─► Priority 7: Contextual Follow-Up Resolution
  │   └── Input contains referents ("it", "that", "them", "do it", "fix it", "open it")
  │       └──► Resolve Referent ──► Select Executor ──► Outcome: .contextualFollowUp
  │
  ├─► Priority 8: Explicit Direct Computer Action (Phase J)
  │   └── Matches local system commands ("open Safari", "mute volume")
  │       └──► Outcome: .computerAction ──► Execute via ComputerActionEngine
  │
  ├─► Priority 9: Explicit Autonomous Task Request
  │   └── Clear execution request ("organize my screenshots", "build the project")
  │       └──► Outcome: .newTask(request: U) ──► Dispatch to TaskManager via Hermes
  │
  ├─► Priority 10: General Conversation (Phase L)
  │   └── Conversational question ("what is Docker?", "tell me a joke")
  │       └──► Outcome: .generalConversation ──► Route to OmniRoute / Local Dialogue
  │
  └─► Priority 11: Ambiguous / Low Confidence Input
      └── Unclear or ambiguous utterance
          └──► Outcome: .unknown ──► Ask for clarification (DO NOT dispatch Hermes)
```

---

# 5. TURN OUTCOME MODEL (`TurnOutcome`)

`TurnOutcome` models the routing decision of the `ConversationalEngine`. It is strictly separated from domain execution state (`TaskState`).

```swift
public enum TurnOutcome: Equatable, Sendable {
    /// Local cancellation requested ("stop", "cancel")
    case cancellation
    
    /// Local status query answered from TaskSnapshot ("what's the status?")
    case statusResponse
    
    /// Answer to a pending clarification prompt
    case clarificationAnswer(text: String)
    
    /// User approval/rejection for a pending confirmation prompt
    case confirmationAnswer(approved: Bool)
    
    /// User response to a pending OS permission block
    case permissionAnswer(retry: Bool)
    
    /// Social acknowledgement ("Great Roger", "Thanks", "Awesome")
    case socialAcknowledgement(text: String)
    
    /// Contextual follow-up resolving pronouns/referents ("Fix it", "Open it")
    case contextualFollowUp(resolvedRequest: String, targetExecutor: ExecutorTarget)
    
    /// Explicit autonomous multi-step execution request for Hermes
    case newTask(request: String)
    
    /// Direct local system command (Phase J)
    case computerAction(actionSpec: ComputerActionSpec)
    
    /// User-triggered screen perception query (Phase K)
    case visualQuery(prompt: String)
    
    /// Non-task general dialogue or query (Phase L)
    case generalConversation(query: String)
    
    /// Ambiguous input where confidence is too low to dispatch
    case unknown(rawInput: String)
}

public enum ExecutorTarget: Equatable, Sendable {
    case hermesResume(sessionId: String)
    case computerActionEngine
    case perceptionService
    case omniRoute
}
```

---

# 6. CONVERSATIONAL STATE MACHINE

```
                           ┌───────────────────────────┐
                           │           IDLE            │
                           └─────────────┬─────────────┘
                                         │ User Request
                                         ▼
                           ┌───────────────────────────┐
                           │          WORKING          │◄─────────────────────────┐
                           └─────────────┬─────────────┘                          │
                                         │                                        │
           ┌─────────────────────────────┼─────────────────────────────┐          │
           │ Hermes Clarification        │ Hermes Confirmation         │ OS Error │ User Resumes
           ▼                             ▼                             ▼          │
┌─────────────────────────┐   ┌─────────────────────────┐   ┌─────────────────────┴───┐
│WAITING_FOR_CLARIFICATION│   │WAITING_FOR_CONFIRMATION │   │ WAITING_FOR_PERMISSION  │
└────────────┬────────────┘   └────────────┬────────────┘   └─────────────┬───────────┘
             │                             │                              │
             └─────────────────────────────┼──────────────────────────────┘
                                           │ User Answer / Approval
                                           ▼
                           ┌───────────────────────────┐
                           │         COMPLETED         │
                           └─────────────┬─────────────┘
                                         │
                   ┌─────────────────────┴─────────────────────┐
                   │ "Great Roger"                             │ "Actually, open it"
                   ▼                                           ▼
     ┌───────────────────────────┐               ┌───────────────────────────┐
     │   SOCIAL_ACKNOWLEDGEMENT  │               │    CONTEXTUAL_FOLLOWUP    │
     └───────────────────────────┘               └───────────────────────────┘
```

---

# 7. CONTEXT MODEL (TIERED LIFETIMES)

Context is partitioned into distinct lifetimes to prevent state corruption:

```
┌─────────────────────────────────────────────────────────────────────────────────┐
│ 1. LIVE TURN CONTEXT (Transient / In-Memory)                                   │
│ - generationID: UUID (Protects active STT/TTS callbacks from stale execution)   │
│ - activeAudioLevel: Float (Microphone RMS level)                                │
│ - liveTranscript: String (Real-time STT streaming buffer)                       │
│ - Lifetime: Discarded upon turn completion or panel hide.                       │
└─────────────────────────────────────────────────────────────────────────────────┘
                                       │
                                       ▼
┌─────────────────────────────────────────────────────────────────────────────────┐
│ 2. ACTIVE TASK CONTEXT (Task-Scoped / Managed by TaskManager)                   │
│ - taskID: UUID (Roger's unique task boundary)                                   │
│ - hermesSessionID: String? (CLI resume identifier, e.g. "20260819_120000_a1b2") │
│ - originalRequest: String                                                       │
│ - state: TaskState (.working, .waitingForClarification, etc.)                   │
│ - pendingInteraction: InteractionPattern?                                       │
│ - Lifetime: Persists throughout the active task lifecycle; retained for follow-up.│
└─────────────────────────────────────────────────────────────────────────────────┘
                                       │
                                       ▼
┌─────────────────────────────────────────────────────────────────────────────────┐
│ 3. SHORT-TERM CONVERSATIONAL CONTEXT (Managed by ContextManager)                 │
│ - lastCompletedTask: TaskSnapshot?                                              │
│ - lastSpokenResponse: String?                                                   │
│ - activeReferents: [String: String] (e.g. "it" -> "/Users/alex/Desktop/Reports")│
│ - Lifetime: Retained during active conversation; expires after 15m idle.       │
└─────────────────────────────────────────────────────────────────────────────────┘
                                       │
                                       ▼
┌─────────────────────────────────────────────────────────────────────────────────┐
│ 4. PERSISTENT MEMORY STORE (Phase M / Local Storage)                            │
│ - User Profile & Preferences ("Name: Alex", "Browser: Safari")                  │
│ - Task Execution Summaries                                                      │
│ - Lifetime: Persists across application restarts.                               │
└─────────────────────────────────────────────────────────────────────────────────┘
```

---

# 8. RESPONSE CONTRACT (`RogerResponse`)

All execution layers return results formatted into a unified response contract before reaching the UI or TTS engine:

```swift
public struct RogerResponse: Equatable, Sendable {
    /// Natural first-person text spoken by Kokoro/Apple TTS
    public let spokenText: String
    
    /// Markdown/formatted text displayed in the SwiftUI panel
    public let displayText: String
    
    /// High-level response category
    public let responseType: ResponseType
    
    /// Controls whether speech output should execute
    public let shouldSpeak: Bool
    
    /// Controls whether UI panel should display text
    public let shouldDisplay: Bool
    
    /// Context passed to ContextManager for future turn referent resolution
    public let followUpContext: [String: String]?
    
    public enum ResponseType: Equatable, Sendable {
        case acknowledgement      // "On it, sir. Organizing your screenshots now."
        case completion           // "Done, sir. The screenshots have been organized."
        case clarificationPrompt  // "Which folder should I use, sir?"
        case confirmationPrompt   // "Should I delete these 14 duplicate files, sir?"
        case errorNotice          // "I ran into a problem, sir. I couldn't access that folder."
        case statusAnswer         // "I'm still working on that, sir. It's been running for 25 seconds."
        case socialReply          // "You're welcome, sir."
        case cancellationNotice   // "Stopping now, sir."
    }
}
```

---

# 9. DETERMINISTIC SAFETY POLICY (`ActionPolicy`)

LLMs propose actions; **deterministic policy code enforces permissions**.

```
                   ┌──────────────────────────────────────────────┐
                   │               PROPOSED ACTION                │
                   └──────┬───────────────────────┘
                                          │
                                          ▼
                   ┌──────────────────────────────────────────────┐
                   │           ActionPolicy Risk Engine           │
                   └──────┬────────────────┬───────────────┬──────┘
                          │                │               │
            Low Risk      │   Medium Risk  │   High Risk   │
       (Read-only/Query)  │ (File Write)   │ (Destructive) │
                          ▼                ▼               ▼
                   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐
                   │    ALLOW    │  │   NOTIFY    │  │   CONFIRM   │
                   │ (Execute    │  │ (Execute &  │  │ (Require    │
                   │ Immediately)│  │  Log State) │  │ User Approval)
                   └─────────────┘  └─────────────┘  └─────────────┘
```

---

# 10. COMPUTER ACTION ENGINE (PHASE J SPECIFICATION)

### Capability Hierarchy:
1. **Native macOS API** (Workspace, NSFileManager)
2. **Accessibility API** (AXUIElement for UI navigation)
3. **Application Automation** (AppleScript / JXA / Shortcuts)
4. **CLI Executables** (Shell commands)
5. **DOM Automation** (Safari WebKit where applicable)
6. **Vision-Assisted Execution** (Perception OCR)
7. **Coordinate Cursor Simulation** (Final fallback)

### Execution & Verification Lifecycle:
```
Proposed Action ──► Select Capability ──► Execute ──► Verify Execution ──► Return Result
```
*Verification Rule*: Successful process execution or API return code does **not** guarantee user-visible completion. Verification must check the target state (e.g. verifying file existence at path or window focus).

---

# 11. PERCEPTION SERVICE (PHASE K SPECIFICATION)

- **On-Demand Capture**: Screenshots are captured **only** when explicitly triggered by a user query (e.g. *"What's on my screen?"* or *"Fix the error in this window"*).
- **Zero Surveillance**: No background screen recording, no automatic window logging, no accessibility event tracking.
- **Immediate Ephemerality**: Image buffers are processed in memory, converted to structured `ScreenObservation` text/OCR coordinates, and immediately freed. Screenshots are never saved to disk.

---

# 12. IDENTIFIER INVARIANTS

Four identifiers must remain strictly isolated:
- `conversationID` (UUID): Identifies an unbroken user conversation session. Owned by `ConversationController`.
- `taskID` (UUID): Identifies one specific Roger task execution lifecycle. Owned by `TaskManager`.
- `hermesSessionID` (String): CLI session identifier emitted on stderr (`session_id: <id>`). Used exclusively with `--resume`. Owned by `HermesService`.
- `generationID` (UUID): Protects asynchronous callbacks across STT, TTS, and UI updates from stale execution. Regenerated on every speech turn or cancellation.

---

# 13. FAILURE & DEGRADATION MATRIX

| Failure Mode | Direct Effect | Fallback Behavior | Spoken / Visual Notification |
| :--- | :--- | :--- | :--- |
| **Kokoro TTS Failure** | Worker process error or exit. | Automatic fallback to `AppleSpeechProvider` (`AVSpeechSynthesizer`). | Seamless transition (Apple voice speaks response). |
| **Hermes CLI Missing / Error** | `HermesService` availability = `false`. | Degrade to basic local commands & social responses. | *"Hermes is currently unavailable, sir."* |
| **Clarification Timeout** | User doesn't answer within 60s. | Expire waiting task state; cancel session cleanly. | *"I didn't get the information I needed, sir, so I stopped there."* |
| **STT Access Denied** | Speech framework permission blocked. | Switch `AppState.mode` to `.text` (Keyboard mode). | Show permission banner with keyboard switch option. |
| **Stale Async Callback** | Callback returns with old `generationID`. | Discard payload; ignore callback. | Silent suppression. |

---

# 14. REVISED PHASE G–N ROADMAP

---

### PHASE G — Conversational Turn Ownership & Context Engine
- **Objective**: Implement `ConversationalEngine`, `TurnOutcome`, and `ContextManager` to correctly resolve turn ownership (social praise, status queries, clarification/confirmation answers, contextual follow-ups, and cancellations) without triggering false Hermes tasks.
- **Scope Limits**: NO OmniRoute, NO long-term memory, NO ComputerActionEngine, NO Perception, NO streaming, NO Hermes rewrite.
- **Subphases**:
  - **G.1 — Turn Ownership**: Implement `ConversationalEngine` & `TurnOutcome` priority evaluation tree.
  - **G.2 — Context Manager**: Implement `ContextManager` for short-term referent tracking.
  - **G.3 — Contextual Routing**: Implement referent resolution ("it", "that") and follow-up routing.
  - **G.4 — Regression & Integration**: Verify complete Phase A–F.2 integration.
- **HARD STOP**: Verification and review before Phase H.

---

### PHASE H — Response Composer & Conversational Output
- **Objective**: Implement `ResponseComposer` and `RogerResponse` contract to format all execution outputs into Roger's natural first-person voice.
- **HARD STOP**: Verification and review before Phase I.

---

### PHASE I — Deterministic Action Policy & Safety Framework
- **Objective**: Implement `ActionPolicy` to categorize execution risk (Low/Medium/High) and mandate user confirmation for high-risk operations.
- **HARD STOP**: Verification and review before Phase J.

---

### PHASE J — Computer Action Engine (Local macOS Automation)
- **Objective**: Implement `ComputerActionEngine` for fast, direct macOS system actions (opening apps, window management) bypassing CLI overhead.
- **HARD STOP**: Verification and review before Phase K.

---

### PHASE K — Perception Service (On-Demand Visual Context)
- **Objective**: Implement explicit, user-triggered screen capture and OCR context generation.
- **HARD STOP**: Verification and review before Phase L.

---

### PHASE L — OmniRoute Conversational Intelligence
- **Objective**: Implement `OmniRoute` gateway for model-agnostic general dialogue when input is not an autonomous task or computer action.
- **HARD STOP**: Verification and review before Phase M.

---

### PHASE M — Persistent Memory Store
- **Objective**: Implement local, structured persistent storage for user preferences and profile facts.
- **HARD STOP**: Verification and review before Phase N.

---

### PHASE N — Low-Latency Conversational Streaming
- **Objective**: Implement sentence-level streaming STT → Reasoning → Kokoro TTS pipeline with full interruption safety.
- **HARD STOP**: Final system sign-off.

---

# 15. INCREMENTAL MIGRATION STRATEGY

To evolve the architecture without breaking existing functional code:

```
Step 1: Create `ConversationalEngine` and `ContextManager` in `Core/Conversation/`.
Step 2: Wrap existing `IntentRouter` inside `ConversationalEngine` as a deterministic pattern helper.
Step 3: Update `ConversationController` to pass user input to `ConversationalEngine.resolveTurn()`.
Step 4: Route `.socialAcknowledgement`, `.statusResponse`, and `.cancellation` outcomes locally.
Step 5: Preserve `TaskManager`, `HermesCLITransport`, `KokoroSpeechProvider`, and `SpeechOutputService` completely intact.
```

---

# 16. PHASE G TEST STRATEGY

Automated tests in `Tests/ConversationalEngineTests.swift` must verify:
1. `"Great Roger"` -> `.socialAcknowledgement` (Zero Hermes dispatches).
2. `"Thanks"` -> `.socialAcknowledgement` (Zero Hermes dispatches).
3. `"Awesome"` -> `.socialAcknowledgement` (Zero Hermes dispatches).
4. `"Okay"` -> `.socialAcknowledgement` when idle.
5. `"Stop"` -> `.cancellation` (Cancels active task & speech).
6. `"Stop"` takes precedence over pending clarification.
7. `"Stop"` takes precedence over pending confirmation.
8. `"Desktop"` during `.waitingForClarification` -> `.clarificationAnswer(text: "Desktop")`.
9. `"Yes"` during `.waitingForConfirmation` -> `.confirmationAnswer(approved: true)`.
10. `"No"` during `.waitingForConfirmation` -> `.confirmationAnswer(approved: false)`.
11. `"Fix it"` with recent error context -> Resolves referent and resumes task context.
12. `"Open it"` after folder creation -> Resolves path referent correctly.
13. `"Create a folder"` -> `.newTask(request: "Create a folder")`.
14. `"What is Docker?"` -> Does NOT create Hermes task (`.generalConversation` or `.unknown`).
15. Ambiguous input -> Does NOT create Hermes task (`.unknown`).
16. Expired clarification -> Reports clean cancellation notice (NO false completion claims).
17. Stale background task events cannot mutate current turn context.
18. Stale `generationID` cannot overwrite active speech.
19. All Phase A–F.2 regression test suites remain 100% green.

---

# 17. ARCHITECTURAL INVARIANTS

1. **Models Propose. Roger Core Decides. Executors Execute. Verifiers Verify.**
2. **Perception is a capability, not the foundation.**
3. **Hermes is an execution engine, not Roger's personality.**
4. **Safety policies must remain deterministic.**
5. **Never substitute `taskID`, `generationID`, `hermesSessionID`, or `conversationID`.**

---

# 18. RISKS & MITIGATIONS

| Risk | Mitigation |
| :--- | :--- |
| **False Task Dispatch** | Strict 11-tier turn ownership evaluation ensures unclassified inputs default to `.unknown` or `.generalConversation` rather than Hermes task dispatch. |
| **Referent Hallucination** | Referent resolution ("it", "that") requires explicit matching against recent active context in `ContextManager`; defaults to clarification request if confidence is low. |
| **Subprocess Hang** | `KokoroSpeechProvider` worker process uses timeout-guarded framed pipes and falls back to `AppleSpeechProvider` automatically. |

---

# 19. FINAL RECOMMENDATION

The revised architecture specification is **approved for Phase G implementation planning**. 

All existing Phase A–F.2 code remains intact as the solid baseline. Phase G will be built incrementally by introducing `ConversationalEngine` and `ContextManager` without rewriting existing underlying services.
