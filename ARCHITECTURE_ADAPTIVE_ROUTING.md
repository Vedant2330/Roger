# ROGER — ADAPTIVE CONVERSATIONAL ROUTING ARCHITECTURE REVIEW (FINAL SPECIFICATION)

**Project**: Roger (Native macOS Voice-First AI Assistant)  
**Location**: `/Volumes/Vedant/vedantsecondary/Projects/Roger`  
**Date**: August 19, 2026  
**Status**: FINAL APPROVED ARCHITECTURAL SPECIFICATION — PRE-IMPLEMENTATION

---

## 1. EXECUTIVE ARCHITECTURAL SUMMARY

Following an architectural audit of the Roger repository, a core system limitation was identified: **Roger's reliance on deterministic pattern/keyword matching inside the conversational layer is brittle, unscalable, and degrades user experience**.

While foundational execution components (`TaskManager`, `HermesCLITransport`, `KokoroSpeechProvider`, `SpeechOutputService`) are robust and performant, attempting to classify user intent through hardcoded phrase dictionaries leads to handling fragility (e.g. preambles) and misclassifications (e.g. greetings producing *"I'm not working on anything right now, sir."*).

To solve this without compromising safety, architectural invariants, or premature scope inflation:
1. **Phase G.2 Scope**: OmniRoute is introduced as a conversational and semantic understanding layer, NOT an unrestricted execution engine.
2. **Minimal G.2 Core Execution Boundary**: G.2 does NOT claim to have Phase I's full deterministic `ActionPolicy`. In G.2, Roger Core receives OmniRoute's capability-oriented proposal, verifies state against `TaskManager.activeSnapshot`, and routes execution directly to `TaskManager` or returns conversational dialogue.
3. **Redesigned Capability-Oriented Proposals**: `ActionProposal` is strongly typed. The model is strictly prohibited from inventing `taskID`, `hermesSessionID`, `generationID`, `conversationID`, arbitrary shell commands, or process handles. Roger Core resolves all identifiers authoritatively.
4. **Deterministic Fast Safety Core**: Emergency stop, cancellation, active binary confirmation, and permission responses remain strictly deterministic in Roger Core (**< 1ms execution**).
5. **No Second Large Phrase Fallback**: If OmniRoute is unavailable, Roger Core provides only minimal deterministic safety/control fallbacks—NOT a secondary massive hardcoded phrase dictionary.
6. **Phase G.2 Context-Ready Contract**: The `ConversationRequest` contract is context-ready from G.2, while rich `ContextManager` referent tracking (`"it"`, `"that"`) is delivered in G.3.
7. **Task Lifecycle & Backend Invariants**: `TaskManager` remains the sole owner of task lifecycles (`taskID`), and `Hermes` remains the isolated execution backend.

---

## 2. CURRENT PROBLEM & REPOSITORY AUDIT

### 2.1 Codebase Inspection Findings
Inspection of the actual codebase reveals the current routing pipeline:

* **`ConversationalEngine.swift`**: Implements a synchronous 11-tier priority evaluation tree (`isCancellation`, `isStatusQuery`, `isContinuationRequest`, `isSocialAcknowledgement`, `isContextualFollowUpCandidate`, `isComputerActionCandidate`, `isExplicitTaskRequest`, `isGeneralConversation`).
* **`ConversationController.swift`**: Evaluates `conversationalEngine.resolveTurn(...)` and maps `TurnOutcome` directly to local response strings or `TaskManager` dispatches.
* **`TurnOutcome.swift`**: Represents turn decisions (`.cancellation`, `.statusResponse`, `.clarificationAnswer`, `.confirmationAnswer`, `.permissionAnswer`, `.socialAcknowledgement`, `.contextualFollowUp`, `.computerAction`, `.visualQuery`, `.newTask`, `.generalConversation`, `.unknown`).
* **`TaskManager.swift`**: Authoritative lifecycle manager for active/background tasks, wrapping `HermesService`.
* **`HermesService.swift` / `HermesCLITransport.swift`**: Manages backend Hermes CLI sub-processes (`hermes session`).

### 2.2 Root Architectural Problem
1. **Combinatorial Explosion**: Natural language has infinite phrasing variations. Supporting `"Create a folder on my desktop"` led to preamble strippers (`"can you please "`), which broke on `"Can you create a folder on my desktop."`. Adding preambles caused greeting collisions (`"What is up?"` matching general/unknown branches).
2. **Context Blindness**: Statements like `"That's interesting"` or `"Wait, I have another idea"` cannot be evaluated in isolation. A static phrase tree has zero understanding of conversational history, current user intent, or open task context.
3. **Misclassification & False Fallbacks**: Unrecognized inputs drop to Tier 11 (`.unknown`), generating *"I'm not working on anything right now, sir."*. This is appropriate for an execution query, but confusing when the user said `"Hello"` or `"Tell me something interesting."`
4. **Hermes Over-Reliance Risk**: Without an intermediate conversational gateway, developers are tempted to pass *every* unclassified input to Hermes. However, Hermes is an autonomous multi-step execution agent, not a low-latency dialogue model. Dispatching `"What's up?"` to Hermes causes unnecessary CLI process spin-up, latency, and unpredictable side effects.

---

## 3. TARGET EXPERIENCE & PRODUCT GOAL

### User Perspective:
```
USER ──► ROGER ──► Continuous Natural Conversation
```
The user experiences Roger as a single, coherent, intelligent personal assistant. The user never needs to know or specify which backend engine (`OmniRoute`, `Hermes`, `ComputerActionEngine`, or local state) handles a request.

### Internal System Architecture:
```
Roger Core
├── Turn Ownership (Deterministic Fast Safety Path vs OmniRoute Semantic Path)
├── Context (Live Turn, Task State, Dialog History)
├── G.2 Core Execution Boundary ──► Phase I ActionPolicy (Deterministic Risk Engine)
├── OmniRoute (Model-Agnostic Conversational & Semantic Gateway)
├── TaskManager (Sole Authoritative Task Lifecycle & TaskID Owner)
├── Hermes (Autonomous Multi-Step Execution Backend)
├── ComputerActionEngine (Direct macOS System Executor - Phase J)
├── Perception (On-Demand Visual Evidence Provider - Phase K)
└── Response Composition (First-Person Voice & Formatting - Phase H)
```

---

## 4. HARD ARCHITECTURAL INVARIANTS & SECURITY PRINCIPLES

### Hard System Invariants:
1. **Roger Core Ownership**: Roger Core owns conversation state, routing decisions, context, policy, identity, task boundaries, and continuity.
2. **OmniRoute Role Boundary**: OmniRoute is purely a conversational and semantic understanding layer. It is **NOT** an unrestricted execution engine.
3. **Hermes Boundary**: Hermes is an autonomous execution backend. Hermes MUST NOT become Roger's default conversational brain or intent router.
4. **TaskManager Ownership**: TaskManager remains the sole authoritative owner of task lifecycles, taskID, Hermes execution, and task state.
5. **No Giant Fallback Dictionaries**: If OmniRoute is offline or unavailable, Roger Core MUST NOT fall back to an expanded deterministic phrase dictionary for conversation. It provides only minimal deterministic safety/control fallbacks.
6. **No Model Identifier Invention**: The model MUST NOT generate `taskID`, `hermesSessionID`, `generationID`, `conversationID`, or arbitrary shell command strings. Roger Core resolves all identifiers from authoritative state.

### Hard Security Principle:
```
MODELS PROPOSE
ROGER CORE DECIDES
EXECUTORS EXECUTE
VERIFIERS VERIFY
ROGER RESPONDS
```
OmniRoute produces structured, capability-oriented proposals (`ActionProposal`). Roger Core retains full decision authority to validate proposals against current state before calling `TaskManager`.

---

## 5. RESOLUTION OF G.2 vs PHASE I ACTION POLICY BOUNDARY

To prevent contradictory architectural claims, Phase G.2 does NOT claim to implement Phase I's full deterministic `ActionPolicy`.

### Minimal G.2 Core Execution Boundary:
In Phase G.2:
1. OmniRoute receives input and returns a `ConversationDecision` containing an optional `ActionProposal`.
2. Roger Core (`ConversationController`) inspects `taskManager.activeSnapshot`:
   - **Case A: Dialogue / QA**: If intent is `.socialDialogue` or `.generalKnowledge`, Roger Core returns `conversationalResponse` to UI/TTS (Zero task dispatches).
   - **Case B: New Task Proposal**: If intent is `.executionTaskProposal` with `.taskExecution(goal)`:
     - If `activeSnapshot == nil` or `activeSnapshot.state.isTerminal` -> Roger Core calls `taskManager.startTask(request: goal)`. TaskManager generates the new `taskID` and manages Hermes process lifecycle.
     - If an active task is running -> Roger Core returns a conversational notification (*"I'm already working on a task, sir."*).
   - **Case C: Resume Pending Task**: If intent is `.contextualFollowUp` with `.resolvePendingInteraction(userInput)`:
     - If active task is in `.waitingForClarification`, `.waitingForConfirmation`, or `.waitingForPermission` -> Roger Core calls `taskManager.resumeActiveTask(with: userInput)` using the active `taskID` from `TaskManager`.
3. **Phase I Evolution**: When Phase I (`ActionPolicy`) is built, it will wrap this exact G.2 boundary with deterministic risk evaluation (ALLOW / CONFIRM / DENY) without requiring any changes to OmniRoute's contract or proposals.

---

## 6. REDESIGNED CAPABILITY-ORIENTED PROPOSALS

`ActionProposal` is redesigned to eliminate arbitrary execution strings and identifier invention.

### 6.1 Context-Ready Request Contract (`ConversationRequest`)
```swift
public struct ConversationRequest: Sendable {
    public let conversationID: UUID
    public let generationID: UUID
    public let userInput: String
    
    // Context-ready fields: populated minimally in G.2, enriched in G.3 by ContextManager
    public let dialogHistory: [TurnHistoryItem]
    public let activeTaskSummary: ActiveTaskSummary?
    public let pendingInteractionState: PendingInteractionState?
    public let availableCapabilities: [CapabilityDescription]
    public let policyConstraints: SecurityConstraints
}
```

### 6.2 Redesigned Output Contract (`ConversationDecision`)
```swift
public struct ConversationDecision: Sendable {
    public let intent: SystemIntentCategory
    public let conversationalResponse: String?
    public let proposedAction: ActionProposal?
    public let confidence: Float
    public let referencedEntities: [String: String]
    public let requiresConfirmation: Bool
}

public enum SystemIntentCategory: String, Codable, Sendable {
    case socialDialogue        // "How are you doing today?"
    case generalKnowledge      // "Why is PostgreSQL preferred here?"
    case executionTaskProposal // "Create a folder on my desktop"
    case systemCapabilityCall  // "Mute my audio volume"
    case contextualFollowUp    // "Delete it now"
    case statusQuery           // "How's that going?"
    case cancellationRequest   // Fallback cancellation proposal
    case ambiguousQuery        // Request user clarification
}

/// Capability-oriented structured proposal.
/// Strictly prohibits model-invented taskIDs, sessionIDs, shell strings, or process handles.
public enum ActionProposal: Equatable, Sendable {
    /// High-level natural language goal for autonomous execution.
    /// TaskManager authoritatively generates taskID and coordinates Hermes CLI.
    case taskExecution(goal: String)
    
    /// User input provided to resolve a pending interaction.
    /// Roger Core maps input to active taskID from TaskManager.activeSnapshot.
    case resolvePendingInteraction(userInput: String)
    
    /// Typed local system capability invocation (Phase J executor).
    case systemCapability(capabilityID: SystemCapabilityID, arguments: [String: String])
    
    /// Structured query for visual screen inspection (Phase K perception).
    case visualInspection(prompt: String)
}

public enum SystemCapabilityID: String, Codable, Sendable {
    case launchApplication
    case setVolumeLevel
    case lockScreen
    case captureScreen
}
```

---

## 7. TURN OWNERSHIP STRATEGY

Turn ownership is divided into two distinct execution pipelines:

```
                            USER UTTERANCE
                                  │
                                  ▼
                        ConversationalEngine
                                  │
         ┌────────────────────────┴────────────────────────┐
         │                                                 │
  [DETERMINISTIC FAST SAFETY PATH]                [SEMANTIC OMNIROUTE PATH]
  - Priority 1: Emergency Stop / Cancel           - Social Dialogue & Greetings
  - Priority 2: Clarification Answer (in state)   - General QA & Technical Questions
  - Priority 3: Affirmative/Negative Confirmation - Execution Task Proposals
  - Priority 4: Permission Answer (in state)      - Conversational Referent Follow-ups
         │                                                 │
         ▼                                                 ▼
   Execute Core Action                             OmniRoute Gateway
   In <1ms (No LLM Call)                                   │
                                                           ▼
                                               Capability-Oriented Decision
                                                           │
                                                           ▼
                                                G.2 Roger Core Boundary
                                            (Resolves TaskIDs & TaskState)
                                                           │
                                                           ▼
                                              Phase I ActionPolicy (Future)
```

---

## 8. CONTEXT STRATEGY & REFERENT RESOLUTION (G.2 vs G.3 BOUNDARY)

* **Phase G.2 Scope**: Introduces the context-ready `ConversationRequest` contract and routes natural dialogue and intent dispatches to OmniRoute.
* **Phase G.3 Scope**: Introduces `ContextManager` to populate rich short-term turn history buffers and perform multi-turn pronoun referent resolution (`"it"`, `"that"`, `"them"`).

---

## 9. HERMES BOUNDARY & EXECUTION DISPATCH

Hermes is an **autonomous multi-step execution backend**, NOT Roger's default conversational brain.

### Boundary Rules:
1. **User Transparency**: The user should never need to mention or know about Hermes.
2. **Dispatch Criterion**: Hermes is engaged ONLY when OmniRoute returns `.taskExecution(goal)`, and Roger Core dispatches `goal` via `TaskManager.startTask(request:)`.
3. **Exclusion List**: The following inputs MUST NEVER invoke Hermes dispatches:
   - Greetings and social dialogue (`"Hello"`, `"How are you?"`)
   - Informational QA (`"What is PostgreSQL?"`, `"Explain Docker"`)
   - Local system control commands (`"Mute volume"`, `"Open Safari"`)
   - Status queries (`"What's the status?"`)

---

## 10. OMNIROUTE DEGRADATION & MINIMAL FALLBACK POLICY

If OmniRoute is offline, unreachable, or fails:
1. **NO Giant Deterministic Fallback**: Roger Core MUST NOT attempt to maintain a massive shadow regex dictionary for conversational chit-chat.
2. **Minimal Safety Fallback**: Roger Core responds with a minimal, clean notification:
   - *"I couldn't reach my conversational engine right now, sir, but safety controls remain active."*
3. **Deterministic Safety Preserved**: Emergency stop, cancellation, status queries, and pending confirmation answers continue to function with zero degradation.

---

## 11. REVISED PHASE G–N ROADMAP

```
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE G.1 — Turn Ownership Baseline (COMPLETED)                          │
│ Strict 11-tier evaluation tree baseline & decoupled TurnOutcome model.  │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE G.2 (REVISED) — OmniRoute Semantic Understanding Layer            │
│ - Integrate in-process OmniRoute client & gateway interfaces.           │
│ - Implement context-ready ConversationRequest & typed ConversationDecision.│
│ - Minimal G.2 Core execution boundary (TaskManager integration).        │
│ - Preserve deterministic fast-path for emergency stop / cancellation.    │
│ - Implement minimal safety fallback if OmniRoute is unavailable.        │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE G.3 (REVISED) — ContextManager & Referent Resolution              │
│ - Implement ContextManager for short-term dialog turn buffer (6 turns). │
│ - Inject context into OmniRoute requests to resolve referents ("it").   │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE G.4 — Phase G Integration & Regression Audit                      │
│ Verify 100% test pass rate across Phase A–G capabilities.               │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE H — Response Composer & Voice Formatting                          │
│ Transform raw outcomes into Roger's natural first-person voice.          │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE I — ActionPolicy & Safety Framework                               │
│ Deterministic risk engine enforcing ALLOW / CONFIRM / DENY gates.        │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE J — ComputerActionEngine (Direct macOS System Automation)          │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE K — Perception Service (On-Demand Visual Context)                 │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE M — Persistent Memory Store                                       │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ PHASE N — Low-Latency Conversational Streaming                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 12. INCREMENTAL MIGRATION PLAN

1. **Step 1 (`Core/Conversation/OmniRouteGateway.swift`)**: Define `OmniRouteGateway` protocol, `ConversationRequest`, `ConversationDecision`, and `ActionProposal` with typed `SystemCapabilityID`.
2. **Step 2 (`ConversationalEngine.swift`)**: Keep Tiers 1–4 strictly deterministic (cancellation, clarification, confirmation, permission). Delegate unclassified non-safety turns to `OmniRouteGateway`.
3. **Step 3 (`ConversationController.swift`)**: Implement the G.2 Core Execution Boundary. Receive `ConversationDecision` from OmniRoute; resolve task execution via `TaskManager.startTask(request:)` or `TaskManager.resumeActiveTask(with:)`.
4. **Step 4 (`ContextManager.swift` in G.3)**: Wire short-term turn buffers to enrich `ConversationRequest.dialogHistory`.

---

## 13. COMPREHENSIVE TESTING STRATEGY

Automated test suites in `Tests/` will validate:

1. **Novel Conversation Tests**:
   - `"Hey Roger, how's your day going?"` -> Natural dialogue (NO task dispatches).
   - `"Why is PostgreSQL better here?"` -> Technical answer (NO task dispatches).
2. **Execution Boundary Tests**:
   - `"Create a folder on my desktop"` -> Generates `.taskExecution(goal: "Create a folder on my desktop")` -> Dispatches `TaskManager.startTask()`.
   - `"What is a desktop folder?"` -> Generates `.generalKnowledge` -> Spoken dialogue (Zero task dispatches).
3. **Deterministic Fast-Path Safety Tests**:
   - `"STOP"` during active work -> Responds in **< 1ms**, cancels active task, halts audio.
   - `"CANCEL"` during pending confirmation -> Immediately cancels pending task state.
4. **Identifier Isolation Tests**:
   - Verify `ActionProposal` contains ZERO model-generated `taskID`, `hermesSessionID`, or shell execution strings.
5. **Minimal Fallback Tests**:
   - When OmniRoute fails/times out -> Roger Core returns minimal service notice without crashing or resorting to a secondary regex table.

---

## 14. ARCHITECTURAL RISKS & MITIGATION MATRIX

| Identified Risk | Potential Impact | Architectural Mitigation |
| :--- | :--- | :--- |
| **OmniRoute Latency** | Voice interactions feel delayed (>1.5s). | 1. Fast deterministic path (<1ms) for emergency controls.<br>2. Low-latency streaming token pipeline in Phase N. |
| **Identifier Hallucination** | Model invents invalid taskIDs or process handles. | **Strict Typed Schema**: `ActionProposal` uses capability IDs and high-level goal strings. Roger Core resolves taskIDs and process state authoritatively. |
| **Hermes Process Inflation** | Simple dialogue launches expensive CLI execution sessions. | `ConversationalEngine` dispatches tasks ONLY when OmniRoute emits `.taskExecution` validated by Core. |
| **Gateway Unavailability** | OmniRoute service or API is unreachable. | Minimal deterministic safety fallback; NO massive hardcoded phrase dictionary fallback. |

---

## 15. FINAL VERDICT

This final architecture specification resolves all contradictions, enforces strict identifier isolation, and establishes a clean G.2 execution boundary while preserving all system invariants.

**Status**: FINAL APPROVED ARCHITECTURAL SPECIFICATION.  
**Constraint**: NO CODE IMPLEMENTATION MODIFICATIONS PERFORMED.
