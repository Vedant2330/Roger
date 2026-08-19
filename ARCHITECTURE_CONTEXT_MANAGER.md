# ROGER — PHASE G.3 FINAL ARCHITECTURE SPECIFICATION
**ContextManager, Short-Term Context & Referent Resolution (Revised Pre-Implementation Design Specification)**

**Project**: Roger (Native macOS Voice-First Personal AI Assistant)  
**Location**: `/Volumes/Vedant/vedantsecondary/Projects/Roger`  
**Date**: August 19, 2026  
**Status**: APPROVED REVISED ARCHITECTURAL DESIGN SPECIFICATION — PRE-IMPLEMENTATION

---

## 1. EXECUTIVE ARCHITECTURAL SUMMARY

Phase G.2 successfully established the **OmniRoute Semantic Conversational Understanding Layer**, enabling Roger to understand novel natural language utterances without relying on brittle, hardcoded phrase dictionaries. OmniRoute runs as a model gateway targeting local endpoint `http://localhost:20128/v1/chat/completions` with model `auto/claude-opus`.

While G.2 answers **"What does the user mean?"**, it does not yet answer **"What is the user referring to?"**. Utterances containing pronouns or contextual referents (*"Open it"*, *"Put my screenshots there"*, *"How many files are in it?"*, *"Delete that"*) currently return:  
*"I understand you're referring to that, sir, but contextual referent resolution is not enabled yet."*

**Phase G.3 introduces `ContextManager` to provide short-term context and referent resolution support.**  
`ContextManager` maintains lightweight turn history and candidate referent evidence (e.g., created folders, referenced files, active application targets), allowing Roger to resolve ambiguous pronouns (*"it"*, *"that"*, *"there"*) into concrete entity candidates before or during OmniRoute semantic evaluation—without violating hard system invariants.

---

## 2. HARD ARCHITECTURAL INVARIANTS

The core security and architectural invariants of Roger remain non-negotiable:

```
MODELS PROPOSE.
ROGER CORE DECIDES.
EXECUTORS EXECUTE.
VERIFIERS VERIFY.
ROGER RESPONDS.
```

1. **Roger Core Authority**: Roger Core (`ConversationController`) owns conversation state, turn boundaries, context snapshotting, and execution decisions.
2. **ContextManager Scope**: `ContextManager` is **NOT** an executor, **NOT** an intent router, **NOT** a second `TaskManager`, and **NOT** long-term persistent memory (Phase M). It provides structured context, maintains candidate referents, and supports referent scoring. It does **NOT** independently decide the complete semantic meaning of an utterance before OmniRoute.
3. **OmniRoute Role**: OmniRoute proposes structured decisions (`ConversationDecision`). It **MUST NOT** own task lifecycles or generate identifiers (`taskID`, `hermesSessionID`, `generationID`, process handles).
4. **TaskManager Lifecycle**: `TaskManager` remains the sole owner of task creation, execution lifecycle, Hermes sub-process tracking, and `taskID`.
5. **No Silent Guessing**: If referent resolution yields ambiguity (multiple candidates of equal plausibility) or low confidence / narrow candidate margin, Roger Core **MUST NOT** choose arbitrarily. It must ask the user for clarification.

---

## 3. IMPLEMENTATION-READINESS CHECK

1. **Who owns context?**  
   `ConversationController` instantiates and owns `ContextManager`.
2. **Who interprets language?**  
   `OmniRouteGateway` (targeting local endpoint `http://localhost:20128/v1/chat/completions` with model `auto/claude-opus`).
3. **Who resolves referents?**  
   `ContextManager` pre-scores referent candidates, OmniRoute proposes contextual bindings, and Roger Core performs final referent validation and path binding.
4. **Who makes execution decisions?**  
   Roger Core (`ConversationController`).
5. **Who executes?**  
   `TaskManager` (wrapping `HermesService` / `HermesCLITransport`).
6. **Who verifies?**  
   Roger Core and native OS filesystem checks (`FileManager.default.fileExists(atPath:)`).
7. **Who owns `taskID`?**  
   `TaskManager`.
8. **Who owns `hermesSessionID`?**  
   `TaskManager` (discovered from Hermes `stderr` stream).
9. **What does `generationID` do?**  
   Protects against stale asynchronous voice input/output callbacks from mutating current state. `generationID` is strictly for stale callback protection and is **NOT** context identity, conversation identity, or task identity.
10. **What is the difference between relevance and validity?**  
    Relevance measures conversational focus/recency (decays over time). Validity measures whether an entity still exists and is accessible. A low-relevance object (e.g. "Reports" after "Archives" is created) remains fully **VALID**. Creating a new object of identical type does **NOT** invalidate prior objects.
11. **What happens when two candidates are equally plausible?**  
    Returns `ReferentResolutionResult.ambiguous`, triggering a natural clarification prompt (*"Did you mean Reports or Archives, sir?"*).
12. **What happens when context becomes stale?**  
    Turn history rotates beyond the bounded history limit; referents decay in relevance score until marked unresolved. Time affects recency ranking, but time alone (e.g. 5 minutes) does **NOT** destroy a valid referent.
13. **What happens when OmniRoute fails?**  
    Deterministic fast safety paths (**Stop**, **Cancel**, **Status**, **pending interactions**) continue working in **<1ms**. Ordinary conversation returns *"I couldn't reach my conversational engine right now, sir, but safety controls remain active."*.
14. **What happens when the object no longer exists?**  
    Roger Core rejects referent binding during validation and prompts the user for clarification. Natural-language text output from Hermes is treated as contextual evidence, **NOT** absolute filesystem truth.
15. **How are hallucinated paths prevented?**  
    The LLM is strictly prohibited from inventing arbitrary filesystem paths. It returns candidate referent keys or display names, which Roger Core maps to verified paths in `ContextManager`.
16. **How does G.3 avoid becoming long-term memory?**  
    G.3 context is strictly in-memory, volatile, short-term (turns/sessions). Persistent SQLite stores and vector embeddings belong to Phase M.
17. **How does G.3 avoid becoming a second intent router?**  
    `ContextManager` never classifies intent or dispatches tasks; it only provides context snapshots and candidate referent scores.
18. **How does G.3 avoid modifying TaskManager?**  
    `ContextManager` observes `TaskManager` via `onEvent` or `TaskSnapshot` read-only inspection without mutating `TaskManager` state.
19. **How does G.3 preserve all G.1/G.2 behavior?**  
    Deterministic fast safety path remains executed first in `ConversationalEngine.resolveTurnFastPath` (<1ms).
20. **How does the architecture remain adaptive instead of becoming another phrase dictionary?**  
    OmniRoute performs full natural language understanding on enriched context payloads; `ContextManager` supplies structured candidate evidence rather than regex phrase rules.

---

## 4. PROPOSED G.3 ARCHITECTURE & COMPONENT FLOW

```
                                USER UTTERANCE
                                      │
                                      ▼
                             ConversationalEngine
                                      │
           ┌──────────────────────────┴──────────────────────────┐
           │                                                     │
[DETERMINISTIC FAST PATH]                               [SEMANTIC PATH]
Stop / Cancel / Status / Waiting                 1. Query ContextManager
(Executes in <1ms)                                  - Fetch Bounded Turn History
           │                                        - Fetch Candidate Referents
           │                                     2. Assemble Enriched ConversationRequest
           │                                             │
           │                                             ▼
           │                                     OmniRoute Gateway
           │                                 (http://localhost:20128/v1)
           │                                 (model: auto/claude-opus)
           │                                             │
           │                                             ▼
           │                                    ConversationDecision
           │                                    (Intent + ActionProposal)
           │                                             │
           └──────────────────────────┬──────────────────┘
                                      ▼
                                 ROGER CORE
                         (ConversationController)
                                      │
                     1. Reconcile Referents & Confidence
                     2. Perform File System / Path Binding
                     3. Dispatch Execution Boundary:
                        - Dialogue QA ──► UI/TTS (0 Tasks)
                        - Task Execution ──► TaskManager.startTask()
                        - Pending Interaction ──► TaskManager.resumeActiveTask()
                        - Ambiguous ──► Clarification Prompt
                                      │
                                      ▼
                           Record Outcome in ContextManager
```

---

## 5. DETAILED DESIGN SPECIFICATION (SECTIONS A–Z)

### A. Current Repository Findings
- **`ConversationalEngine.swift`**: Fast-path evaluates Priority 1 (cancellation), Priority 2–4 (pending clarification/confirmation/permission), Priority 5 (status/continuation). Unclassified turns build `ConversationRequest` and call `OmniRouteGateway`.
- **`ConversationController.swift`**: MainActor-isolated controller owning `TaskManager` and `ConversationalEngine`. Receives `ConversationResponse` and triggers UI/TTS updates.
- **`OmniRouteGateway.swift`**: `DefaultOmniRouteGateway` sends JSON POST to `http://localhost:20128/v1/chat/completions` with model `auto/claude-opus` & `"stream": false`. Strips markdown code fences (` ```json `) from responses.
- **`TaskManager.swift`**: Sole owner of task lifecycle (`taskID`, `activeSession`, `startTask`, `resumeActiveTask`, `cancelActiveTask`).

### B. Current G.2 Architecture
G.2 successfully decoupled semantic intent recognition from static phrase regex tables. OmniRoute proposes structured decisions (`SystemIntentCategory`, `ActionProposal`). However, when presented with a pronoun (*"it"*, *"there"*), OmniRoute receives no turn history or candidate entities, forcing it to classify the utterance as `.contextualFollowUp` without actionable parameters.

### C. Proposed G.3 Architecture
G.3 introduces `ContextManager` as an in-memory, thread-safe context provider. `ContextManager` maintains two primary collections:
1. **Turn History Buffer**: Ring buffer of the last 6 conversational turns (configurable implementation bound).
2. **Referent Registry**: Active table of candidate entities created during execution or referenced in conversation.

Before OmniRoute is invoked, `ConversationalEngine` fetches a `ContextSnapshot` from `ContextManager` and embeds the turn history and referent candidates into `ConversationRequest`. OmniRoute evaluates the utterance in full context and returns an enriched `ConversationDecision`. Roger Core validates confidence, candidate margin, and entity binding before executing via `TaskManager`.

### D. Context Model
```swift
public struct ContextSnapshot: Sendable, Equatable {
    public let dialogHistory: [TurnHistoryItem]
    public let activeTask: ActiveTaskSummary?
    public let lastCompletedTask: ActiveTaskSummary?
    public let candidateReferents: [ReferentSummary]
    public let timestamp: Date
}
```

### E. Turn History Model
```swift
public struct TurnHistoryItem: Codable, Equatable, Sendable {
    public let role: String // "user" or "assistant"
    public let text: String
    public let timestamp: Date
    public let generationID: UUID?
}
```
*Bounded history limit*: Default 6 turns (3 complete round-trips). This is a tunable implementation parameter, not an unchangeable law.

### F. Referent Model
```swift
public enum ReferentType: String, Codable, Sendable {
    case folder
    case file
    case application
    case taskResult
    case textSelection
}

public enum ReferentValidityState: String, Codable, Sendable {
    case valid
    case unverified
    case invalid
}

public struct StructuredReferent: Codable, Equatable, Sendable {
    public let id: UUID
    public let type: ReferentType
    public let displayName: String
    public let pathOrLocation: String?
    public let associatedTaskID: UUID?
    public let createdAt: Date
    public var lastReferencedAt: Date
    public var relevanceScore: Float
    public var validityState: ReferentValidityState
}

public struct ReferentSummary: Codable, Equatable, Sendable {
    public let referentKey: String // e.g. "ref_robotics_1"
    public let type: ReferentType
    public let displayName: String
    public let pathOrLocation: String?
}
```

### G. Referent Lifecycle & Invalidation Rules
1. **Creation**: A referent is registered when `TaskManager` completes a task with verifiable artifacts or when OmniRoute identifies a named entity.
2. **Co-existence (No Superseding Invalidation)**:
   - Creating a new object (e.g., "Archives") **DOES NOT** invalidate an existing object of the same type (e.g., "Reports"). Both remain `valid`.
   - Time decays a referent's *relevance score*, NOT its *validity*.
3. **Invalidation**: A referent is marked `invalid` **ONLY** when:
   - File/directory is deleted or verified missing.
   - Associated task is explicitly cancelled prior to creation.
   - Explicit user invalidation occurs (*"Forget that folder"*).
4. **Expiration / Removal**: Low-relevance referents roll off the active candidate pool when capacity limits are exceeded or session resets, but remain valid if referenced explicitly by name.

### H. Referent Ranking & Resolution Algorithm

```
User Utterance
 ↓
OmniRoute Semantic Interpretation (returns candidate referent key or name)
 ↓
Contextual Reference Candidates
 ↓
Candidate Type Filtering
 ↓
Evidence-Based Scoring
 ↓
Confidence + Candidate Margin Evaluation
 ↓
 ┌───────────────┬───────────────┬───────────────┐
 │               │               │
RESOLVED       AMBIGUOUS      UNRESOLVED
```

#### Multi-Factor Scoring Formula:
$$\text{Relevance} = (W_{\text{recency}} \cdot S_{\text{recency}}) + (W_{\text{task}} \cdot S_{\text{task}}) + (W_{\text{type}} \cdot S_{\text{type}}) + (W_{\text{mention}} \cdot S_{\text{mention}})$$
- $W_{\text{recency}} = 0.40$
- $W_{\text{task}} = 0.30$ (Bonus if associated with active/last completed task)
- $W_{\text{type}} = 0.20$ (Compatibility with pronoun e.g., "there" → folder/location)
- $W_{\text{mention}} = 0.10$ (Explicit name match bonus)

### I. Ambiguity Handling
Resolution outcome uses structured states:
```swift
public enum ReferentResolutionResult: Equatable, Sendable {
    case resolved(referent: StructuredReferent)
    case ambiguous(candidates: [StructuredReferent])
    case unresolved(reason: String)
}
```

#### Decision Rules:
- **RESOLVED**: Top candidate score $\ge \text{MinConfidence}$ AND $(\text{Top Score} - \text{Runner Up Score}) \ge \text{MinMargin}$.
  - *Example*: Reports = 0.92, Archives = 0.31 → Margin = 0.61 → **RESOLVED**.
- **AMBIGUOUS**: Top candidate score $\ge \text{MinConfidence}$ BUT $(\text{Top Score} - \text{Runner Up Score}) < \text{MinMargin}$.
  - *Example*: Reports = 0.81, Archives = 0.79 → Margin = 0.02 → **AMBIGUOUS**.
  - Roger Core returns clarification prompt: *"Did you mean Reports or Archives, sir?"*.
- **UNRESOLVED**: Top candidate score $< \text{MinConfidence}$.
  - Roger Core asks user for explicit object details.

*(Note: Threshold parameters like 0.75 or margin 0.15 are implementation/tuning parameters, not architectural invariants).*

### J. OmniRoute Integration
`ConversationRequest` is extended with safe referent summaries:
```swift
public struct ConversationRequest: Equatable, Sendable {
    public let conversationID: UUID
    public let generationID: UUID
    public let userInput: String
    public let dialogHistory: [TurnHistoryItem]
    public let activeTaskSummary: ActiveTaskSummary?
    public let pendingInteractionState: PendingInteractionState?
    public let availableCapabilities: [CapabilityDescription]
    public let availableReferents: [ReferentSummary] // G.3 Context Addition
    public let policyConstraints: SecurityConstraints
}
```
**Privacy Protection**: Internal `taskID`, `hermesSessionID`, and system process handles are **NOT** sent to OmniRoute. Only safe `ReferentSummary` objects containing safe keys, types, and display names are provided.

### K. TaskManager Relationship
- `TaskManager` remains completely untouched and authoritative for task lifecycle and `taskID`.
- `ContextManager` observes `TaskManager.onEvent` or `activeSnapshot` in read-only mode to extract completed task artifacts.
- Natural-language output from Hermes is treated as *contextual evidence*, not absolute filesystem truth.

### L. ConversationController Relationship
- `ConversationController` owns `@MainActor`-isolated `ContextManager`.
- Interaction flow:
  1. `handleUserInput` receives text.
  2. `ContextManager.recordUserTurn(text, generationID: generationID)`.
  3. `ConversationalEngine.resolveTurn` queries `ContextManager.getSnapshot()`.
  4. Outcome processed by Roger Core execution boundary.
  5. `ContextManager.recordAssistantTurn(response.text, generationID: generationID)`.

### M. Identifier Separation
Four distinct identifiers:
- **`conversationID`**: Identifies Roger conversational session.
- **`taskID`**: Identifies Roger execution task lifecycle (`TaskManager`).
- **`hermesSessionID`**: Identifies backend Hermes execution session (`--resume`).
- **`generationID`**: Identifies input/output generation request lifecycle.

### N. `generationID` Stale Protection
`generationID` is strictly used for stale callback protection. If an asynchronous response or voice callback returns with a mismatched `generationID` (due to user interruption or cancellation), `ContextManager` ignores the stale turn update.

### O. Privacy Boundary & Data Minimization
- Only short-term dialog turns (max 6) and top referent candidates (max 5) are included in `ConversationRequest`.
- No filesystem scanning, background surveillance, window title tracking, or private environment variable dumping.

### P. Failure Handling
- **OmniRoute Unavailable**: Fast safety controls (**Stop**, **Cancel**, **Status**, **pending interactions**) execute deterministically (<1ms). Ordinary conversation returns *"I couldn't reach my conversational engine right now, sir, but safety controls remain active."*. `ContextManager` state remains intact.
- **Referent Unresolved**: User is prompted to specify the target object naturally.

### Q. Concurrency Model
- `ContextManager` is `@MainActor`-isolated, guaranteeing single-threaded concurrency alignment with `ConversationController` and `TaskManager` without locks.

### R. Test Architecture
Automated tests in `Tests/PhaseG3Tests.swift` will validate:
1. Turn history retention and bounded ring buffer rotation.
2. Referent registration without superseding valid same-type candidates (Reports + Archives co-existence).
3. Evidence-based referent scoring and recency decay.
4. Ambiguity handling (small margin between candidates → `AMBIGUOUS` outcome → clarification prompt).
5. Task cancellation clearing pending interaction state without wiping turn history.
6. Identifier protection (`taskID`, `hermesSessionID`, `generationID` immutability).
7. 100% pass across all existing G.1 and G.2 regression test targets.

### S. Manual Acceptance Scenarios

#### Scenario 1 (Location Referent)
- User: *"Create a folder called Robotics on my Desktop."* → Task completes.
- User: *"Put my screenshots there."* → "there" resolves to `~/Desktop/Robotics`.

#### Scenario 2 (Entity Referent)
- User: *"Create a folder called Robotics."* → Task completes.
- User: *"Open it."* → "it" resolves to `Robotics`.

#### Scenario 3 (Ambiguity & Co-existence)
- User: *"Create Reports."* → Task completes.
- User: *"Create Archives."* → Task completes.
- User: *"Open it."* → Both Reports and Archives are valid. Margin is narrow → **AMBIGUOUS**.
- Roger: *"Which one would you like me to open, sir—Reports or Archives?"*.

#### Scenario 4 (Time vs. Validity)
- User: *"Create a folder called Robotics."* → Task completes.
- 20 minutes elapse with no intervening folder creation.
- User: *"Open it."* → Robotics remains valid and resolves.

#### Scenario 5 (Cancellation Protection)
- User: *"Create Robotics."* → User says *"Stop"* → Task cancels cleanly. Context registers task cancellation and does not execute creation.

#### Scenario 6 (Referent Resolution vs. Action Policy)
- User: *"Create Robotics."* → Task completes.
- User: *"Delete that."* → "that" resolves to `Robotics`.
- G.3 resolves referent `Robotics`. Execution boundary in Phase I will evaluate whether deletion requires user confirmation.

### T. Exact Files Expected to Change During Implementation
1. `Core/Conversation/OmniRouteGateway.swift` (add `ReferentSummary` to `ConversationRequest`)
2. `Core/Conversation/ConversationalEngine.swift` (pass `ContextSnapshot` to `OmniRouteGateway`)
3. `Core/Conversation/ConversationController.swift` (instantiate `ContextManager` & record turn history)
4. `Package.swift` (add `RogerPhaseG3Test` target)

### U. Protected Files (Untouched)
- `Core/Tasks/TaskManager.swift`
- `Core/Tasks/TaskSession.swift`
- `Hermes/HermesService.swift`
- `Hermes/HermesCLITransport.swift`
- `Services/SpeechOutputService.swift`
- `Services/KokoroSpeechProvider.swift`
- All UI views (`PanelContentView.swift`, `ListeningView.swift`, `ThinkingView.swift`)

### V. Migration Sequence
Current G.2 → Create `ContextManager.swift` → Extend `ConversationRequest` → Wire `ContextManager` into `ConversationController` → Add `PhaseG3Tests.swift` → Full regression check.

### W. Remaining Architectural Risks & Mitigations
- **Risk**: Hallucinated file paths from model.  
  **Mitigation**: Roger Core performs referent key matching against `ContextManager` registry and verifies path existence via `FileManager`.
- **Risk**: Over-eager invalidation.  
  **Mitigation**: Identical-type object creation does NOT invalidate prior referents.

### X. Final Implementation Checklist
- [ ] `@MainActor final class ContextManager` created in `Core/Conversation/ContextManager.swift`.
- [ ] `TurnHistoryItem` ring buffer implemented (bounded turn history).
- [ ] `StructuredReferent` registry implemented with evidence scoring.
- [ ] `ReferentResolutionResult` handling (.resolved, .ambiguous, .unresolved).
- [ ] `ConversationRequest` extended with `availableReferents`.
- [ ] `ConversationController` wired to `ContextManager`.
- [ ] Zero changes to `TaskManager`, `Hermes`, or UI views.
- [ ] All automated tests in `Tests/PhaseG3Tests.swift` pass 100%.

---

## 6. REVISION SUMMARY

All 6 required architectural corrections have been updated in `ARCHITECTURE_CONTEXT_MANAGER.md`:
1. **Correction 1**: `ContextManager` provides context and candidate evidence; OmniRoute interprets language; Roger Core decides.
2. **Correction 2**: Referents are **NEVER** invalidated merely because another object of the same type is created (Reports & Archives co-exist).
3. **Correction 3**: Time influences recency decay, NOT absolute object validity.
4. **Correction 4**: 0.75 is a tunable parameter; resolution evaluates score margin between candidates to detect ambiguity.
5. **Correction 5**: Natural language output from Hermes is treated as contextual evidence, not absolute filesystem truth.
6. **Correction 6**: `generationID` is used exclusively for stale callback protection.

---

### HARD STOP
Phase G.3 Revised Architecture Specification is updated on disk at `ARCHITECTURE_CONTEXT_MANAGER.md`.

- **Zero Swift implementation files modified.**
- **Zero test files modified.**
- **Zero production code created.**

Awaiting explicit architectural approval before any G.3 implementation begins.
