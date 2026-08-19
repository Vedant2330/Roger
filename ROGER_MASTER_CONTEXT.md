# ROGER — MASTER PROJECT CONTEXTop

Version: 0.1
Date: 2026-08-18
Project: Roger
Platform: macOS
Project path: /Volumes/Vedant/vedantsecondary/Projects/Roger

## 1. PROJECT IDENTITY

Roger is a native macOS, voice-first personal AI assistant powered by Hermes.

Long-term goal: make Roger feel like an always-available desktop assistant rather than a conventional chatbot window.

Core principle:

> Roger is the conversational and interaction layer. Hermes is the execution brain.

The user should feel that they are talking to Roger, not operating a CLI called Hermes.

Roger should eventually support:
- voice commands through a global hotkey
- natural voice responses
- complex task execution through Hermes
- live task status
- clarification and confirmation requests
- permission handling
- background tasks while the UI is hidden
- interruption and cancellation
- explicit screen-context assistance
- dictation
- visual guidance
- skills/integrations
- useful conversational/task context

## 2. PRODUCT INSPIRATION — HEYCLICKY

HeyClicky is the primary product/experience inspiration for Roger.

This is inspiration for product philosophy, not a request to clone proprietary code, branding, assets, or implementation.

Relevant principles:
- voice-first desktop interaction
- low-friction hotkey access
- floating/ambient desktop presence
- screen awareness
- contextual assistance
- visual guidance
- autonomous/background agents
- conversational interaction during tasks
- strong cancellation/control
- minimal UI
- polished micro-interactions
- privacy-conscious ephemeral context

Desired direction:

> HeyClicky-like desktop experience + Hermes as the execution engine.

Long-term inspiration includes:
- voice/realtime interaction
- on-demand screen awareness
- visual annotations and guidance
- background agents
- task HUD/status
- universal dictation
- profile/volatile memory
- skills/integrations
- privacy controls

Build incrementally; do not rewrite Roger.

## 3. CURRENT CORE ARCHITECTURE

High level:

USER
 ↓
Roger UI / Voice Interaction
 ↓
Roger interaction layer
 ↓
HermesService
 ↓
HermesCLITransport
 ↓
Hermes CLI process
 ↓
Hermes reasoning/tools/execution

Voice pipeline:

Microphone
 ↓
Apple SFSpeechRecognizer + AVAudioEngine
 ↓
SpeechManager
 ↓
Transcript
 ↓
Hermes
 ↓
Response
 ↓
SpeechOutputService
 ├── ElevenLabs
 └── Apple AVSpeechSynthesizer fallback

Cancellation:

User Stop / Emergency Stop
 ↓
Speech recognition cancellation
 ↓
TTS cancellation
 ↓
HermesService.cancelCurrentRequest()
 ↓
Roger-owned Hermes Process
 ↓
SIGTERM
 ↓
grace period
 ↓
SIGKILL fallback

Roger only terminates Hermes processes Roger itself spawned.

NEVER use:
- killall hermes
- pkill hermes
- global Hermes process termination

## 4. CURRENT WORKING FEATURES

Roger currently has:
- native Swift/SwiftUI macOS application
- floating NSPanel
- global ⌥ Space hotkey
- voice-first interaction
- Apple SFSpeechRecognizer
- AVAudioEngine
- real-time partial transcript
- 1.4 second silence auto-submit
- RMS microphone level metering
- keyboard fallback
- Hermes CLI integration
- Hermes session resume
- Roger-owned Hermes process tracking
- process-group cancellation
- SIGTERM/SIGKILL fallback
- Emergency Stop / Stop Work
- ElevenLabs TTS
- Apple AVSpeechSynthesizer fallback
- Markdown cleanup before speech
- voice lifecycle generation UUID protection
- Listening / Thinking / Speaking / Response architecture
- polished Listening UI
- native macOS window geometry work

## 5. VOICE INPUT

Speech-to-text uses Apple SFSpeechRecognizer + AVAudioEngine.

Existing protections:
- generation UUID protection
- unconditional audio tap cleanup
- audioEngine.reset()
- speech recognizer availability guard
- session lifecycle logging
- stale callback protection
- duplicate final-transcript prevention
- 1.4s silence detection
- final-transcript fallback handling

Previously fixed issues:
- repeated cleanup/invalidation of one VoiceSession
- intermittent stuck "Listening... Speak up..." state
- orphaned audio taps
- stale callbacks
- duplicate submission

Do not casually rewrite SpeechManager.

## 6. TTS

Current architecture:

SpeechOutputService
 ├── ElevenLabsSpeechProvider
 └── AppleSpeechProvider

ElevenLabs configuration currently uses:
- Voice: Roger — Laid-Back, Casual, Resonant
- Voice ID: CwhRBWXzGAHq8TQ4Fs17
- Model: eleven_flash_v2_5

Live ElevenLabs integration has been verified.

Fallback:
ElevenLabs failure → Apple AVSpeechSynthesizer.

Secrets must never be hardcoded or exposed in logs.

## 7. HERMES CLI EMPIRICAL AUDIT

Hermes executable:

/Volumes/Vedant/vedantsecondary/.local/bin/hermes

Phase 0 was empirically completed. These findings are authoritative.

### Quiet mode

hermes chat -q "<query>" --quiet --source roger

stdout:
- final assistant response
- optional toolset warning lines

stderr:
- session_id: <session_id>

### One-shot

-z / --oneshot produces final response on stdout.
Session ID is not emitted in one-shot mode.

### Buffering

CRITICAL:
Hermes `-q` output is TURN-BUFFERED.

There is no reliable real-time token streaming through the current non-interactive pipe.

Do not design Roger around fictional live Hermes token streaming.

### Intermediate activity

Intermediate tool/activity output is suppressed in --quiet mode.

Do not assume Roger can observe every tool action.

### Clarification / confirmation

Clarification and confirmation requests appear as ordinary natural-language assistant output.

There are no guaranteed markers such as:
- [PROGRESS]
- [PROMPT:CLARIFY]
- [PROMPT:CONFIRM]

Do not invent these markers.

### Permission behavior

Tools encountering OS permission blocks report failures in tool results; Hermes returns natural-language error/summary output.

Native macOS permissions are conceptually distinct from conversational clarification/confirmation.

### Resume

--resume <sessionID> works across separate Hermes child-process invocations.

This is critical for future clarification/confirmation routing.

### Exit codes

0 = success
1 = error
2 = CLI argument error
143 = SIGTERM
137 = SIGKILL

### stdin

In tested non-interactive `-q` mode, stdin does not provide a persistent interactive conversation channel.

Do not assume Hermes is an interactive stdin conversation.

## 8. COMPLETED PHASES

### Phase 0 — Hermes Empirical Audit
STATUS: COMPLETE

Result:
READY FOR PHASE A

### Phase A — Task Domain Models
STATUS: COMPLETE AND APPROVED

Created:
- Core/Tasks/TaskState.swift
- Core/Tasks/TaskSession.swift
- Core/Tasks/TaskSnapshot.swift
- Core/Tasks/TaskEvent.swift
- Tests/TaskModelTests.swift

Package.swift was modified only to add RogerTaskModelTest.

Tests passed:
- swift run RogerTaskModelTest
- swift run RogerVoiceTest
- swift run RogerCancellationTest
- swift run RogerTest

Build passed:
- swift build --product Roger

No runtime systems were changed.

## 9. PHASE A DATA MODELS

### TaskSession

Represents one Roger-owned conversational task.

Current fields include:
- taskID: UUID
- generationID: UUID
- hermesSessionID: String?
- originalRequest: String
- state: TaskState
- startedAt: Date
- lastUpdatedAt: Date
- activitySummary: String?
- clarificationPrompt: String?
- confirmationPrompt: String?
- permissionDescription: String?
- resultText: String?
- errorText: String?

### TaskState

Current states:
- idle
- working
- waitingForClarification
- waitingForConfirmation
- waitingForPermission
- completed
- failed
- cancelled

### TaskSnapshot

Immutable/value-oriented task representation for future UI/consumers.

Contains:
- taskID
- generationID
- hermesSessionID
- originalRequest
- state
- startedAt
- snapshotDate
- activitySummary
- clarificationPrompt
- confirmationPrompt
- permissionDescription
- resultText
- errorText

Provides elapsedTime.

### TaskEvent

Current domain events:
- taskCreated
- processStarted
- sessionAssigned
- outputReceived
- clarificationRequested
- confirmationRequested
- permissionRequired
- completed
- failed
- processExited
- cancelled

These are domain representations only. Phase A did not implement Hermes parsing.

## 10. IDENTIFIER RULES

Three identifiers must remain distinct:

### Roger Task UUID
Identifies one Roger task lifecycle.

### Generation UUID
Existing voice/request generation protection. Prevents stale asynchronous callbacks from mutating current state.

### Hermes Session ID
String returned by Hermes on stderr:
session_id: <id>

Used with --resume.

Never merge these identifiers.

A stale task must never mutate a newer task.

## 11. CURRENT ARCHITECTURAL PROBLEM

Current flow is too close to:

User speaks
 ↓
Roger sends Hermes request
 ↓
Roger waits
 ↓
Hermes finishes
 ↓
Roger receives final response
 ↓
Roger speaks

Problems:
- no conversational interaction during long-running work
- no useful status interaction
- clarification is difficult
- confirmation is difficult
- poor task visibility
- feels like a voice wrapper around a CLI

Target:

USER
 ↓
Roger Conversation Layer
 ↓
Task Manager / Active Task
 ↓
Hermes
 ↓
Execution

Roger owns:
- voice interaction
- task lifecycle
- status
- acknowledgements
- clarification routing
- confirmation routing
- permission state
- cancellation
- conversational responses
- UI state

Hermes owns:
- reasoning
- planning
- tools
- execution

## 12. DESIRED CONVERSATIONAL EXPERIENCE

User:
"Roger, organize my screenshots."

Roger immediately:
"On it, sir. I'm organizing your screenshots now."

Hermes starts immediately.

Acknowledgement TTS MUST NOT block Hermes execution.

User:
"What's the status?"

Roger:
"I'm still working on it."

or:
"I'm still working on it. I've been working for about 30 seconds."

Status should be answered locally from TaskSnapshot whenever possible.

Do not create a new Hermes task for a local status query.

## 13. FIRST-PERSON ROGER VOICE

Roger should speak in first person.

Good:
- "On it, sir. I'm working on that now."
- "I'm still working on it, sir."
- "Which folder should I use, sir?"
- "I found 12 duplicates. Should I remove them?"
- "Got it. Continuing."
- "Done, sir."
- "Stopping now."

Avoid:
- "Hermes is still working on your task."
- "Which folder should Roger use?"
- "Task is currently executing."

Use "sir" selectively, not in every sentence.

Task models remain neutral. Natural-language first-person behavior belongs in the Conversation/Acknowledgement layer.

## 14. TARGET TASK STATES

WORKING:
- show task description
- show truthful activity if available
- show elapsed time
- Stop/Emergency Stop

Do not fabricate percentages.

WAITING_FOR_CLARIFICATION:
Hermes asks a question; Roger asks the user naturally; the answer returns to the existing Hermes session.

WAITING_FOR_CONFIRMATION:
Roger asks for approval; user response returns to the existing task.

WAITING_FOR_PERMISSION:
Distinct from conversational confirmation. Surface appropriate native macOS permission flow when needed.

COMPLETED:
"Done, sir. I've finished organizing them."

FAILED:
"I ran into a problem, sir. I couldn't complete that."

CANCELLED:
"Stopping now, sir."

## 15. CONVERSATIONAL INTERRUPTION

While Hermes works:

"What's the status?"
→ local Roger handling; do not cancel or create a new Hermes task.

"Stop."
→ local cancellation.

"Continue."
→ route to active task only when appropriate.

"Actually, also organize the videos."
→ V1 should prefer one active Hermes task plus a deterministic conversational follow-up policy rather than complex multi-task concurrency.

## 16. BACKGROUND TASK PRINCIPLE

The floating Roger panel must not own task lifecycle.

Correct:

TaskManager
 ↓
Hermes continues
 ↓
Panel hidden
 ↓
Hermes continues
 ↓
User summons Roger
 ↓
TaskSnapshot restored

If waiting for clarification, show the clarification on reopen.

If completed while hidden, show completed state on reopen.

## 17. EMERGENCY STOP

Eventually cancels:
- voice recognition
- TTS
- active Roger-owned Hermes task
- task controller state

Must remain scoped to Roger-owned processes.

Repeated cancellation must be safe:
cancel()
cancel()
cancel()

No crashes, duplicate completion, or stale callbacks.

## 18. LONG-TERM HEYCLICKY-INSPIRED ROADMAP

After conversational agent layer:

### Voice
- low-latency voice
- multilingual support
- configurable voice
- push-to-talk
- hands-free modes

### Screen awareness
- on-demand screen capture
- ephemeral screenshots
- screen-context reasoning
- explicit user-triggered visual context

No proactive surveillance.

### Visual guidance
- arrows
- target rings
- annotations
- step-by-step guidance
- app-aware assistance

### Dictation
- universal macOS text insertion
- voice dictation into native/Web/Electron applications
- auto-formatting
- user dictionary

### Agent workflows
- long-running Hermes tasks
- visible task status
- background execution
- confirmations
- task history

### Memory
Potential future:
PROFILE = permanent preferences
VOLATILE = current project/task context

### Skills/integrations
Potential future:
- Gmail
- Google Calendar
- Drive
- Notion
- Linear
- Slack
- Supabase
- Apple Notes
- Reminders
- other Hermes-supported services

### Skills library
Eventually:
- built-in skills
- community skills
- custom skills
- team/private skills

## 19. PRIVACY PRINCIPLES

Future screen awareness should be:
- explicitly triggered
- ephemeral
- not proactively monitoring the desktop
- not unnecessarily storing screenshots

Do not introduce:
- background app-title tracking
- window-handle tracking
- tab-title tracking
- accessibility-event surveillance
- persistent screen capture
- unnecessary telemetry

Never hardcode API keys.

## 20. CURRENT UI DIRECTION

Current UI direction:
- native macOS
- premium
- compact
- minimal
- dark/material
- restrained blue accent
- voice-first
- not a generic web dashboard

Listening UI is a protected baseline.

Completed/polished areas include:
- visual foundation
- compact floating panel
- material background
- rounded geometry
- subtle border/shadow
- refined header
- Voice/Type controls
- RMS-reactive microphone ring
- compact RMS visualization
- Listening state
- transcript presentation
- accessibility labels

NSPanel geometry refinement is/was separately in progress around:
- actual window silhouette
- traffic-light positioning
- content bounds
- rounded corners
- border
- clipping
- shadow

Actual NSPanel and SwiftUI surface should feel like one coherent macOS window.

## 21. DEVELOPMENT PHILOSOPHY

Build incrementally.

Preferred workflow:

Sonnet:
architecture / review / empirical investigation

↓

Opus:
focused implementation

↓

tests

↓

manual verification when appropriate

↓

review

↓

Git checkpoint

↓

next phase

Each phase must have a HARD STOP.

Do not let an implementation agent silently implement future phases.

## 22. CURRENT PHASE ROADMAP

PHASE 0 — Hermes empirical audit
COMPLETE

PHASE A — Task domain models
COMPLETE / APPROVED

PHASE B — Asynchronous Hermes Transport Adapter
NEXT

PHASE C — TaskManager / task lifecycle orchestration
FUTURE

PHASE D — ConversationController / IntentRouter / acknowledgements
FUTURE

PHASE E — Clarification / confirmation / permission routing
FUTURE

PHASE F — UI + voice integration
FUTURE

PHASE G — Full regression / conversational stress testing
FUTURE

## 23. PHASE B DEFINITION

Phase B is NOT fake Hermes streaming.

Correct name:

ASYNC HERMES TRANSPORT ADAPTER

Goal:
Make Hermes execution asynchronous and observable without modifying Hermes.

Expected:

Hermes Process
 ├── stdout → final response
 └── stderr → session_id

 ↓

Roger async transport

 ↓

domain events

AsyncStream/AsyncThrowingStream may be used as Roger's internal event delivery mechanism.

This does NOT mean Hermes itself is streaming.

Phase B should support observation of:
- process started
- stderr received
- session ID discovered
- stdout received
- process exited
- cancellation
- transport error

Do not fabricate live tool/progress events.

## 24. PHASE B PROTECTED SYSTEMS

Do not modify:
- SpeechManager
- SpeechSynthesizerManager
- SpeechOutputService
- ElevenLabs
- Apple TTS
- UI
- AppState behavior
- PanelManager
- Listening UI
- Emergency Stop semantics
- generation UUID protection

Prefer changes limited to:
- Hermes/HermesTransport.swift
- Hermes/HermesCLITransport.swift
- related transport tests
- minimal Package.swift if needed

## 25. PHASE B TESTING

At minimum:
1. Async Hermes request starts without blocking caller.
2. Process launches.
3. stdout final response captured.
4. stderr session ID captured.
5. Correct request gets correct session ID.
6. Exit 0 = success.
7. Exit 1 = failure.
8. Exit 2 = failure.
9. Exit 143 = cancellation.
10. Exit 137 = cancellation when cancellation was requested.
11. Repeated cancellation safe.
12. Completion exactly once.
13. Cancellation cannot be followed by success.
14. Late stdout cannot resurrect cancelled request.
15. Old process cannot mutate newer request.
16. Sequential Hermes requests work.
17. --resume works.
18. Launch failures handled.
19. Existing tests remain green.
20. Real Hermes integration remains green.

No fake streaming progress tests.

## 26. MANUAL TESTING STRATEGY

Do not manually stress-test every tiny phase.

Use:
Phase-specific automated tests
 ↓
small manual smoke test when runtime behavior changes
 ↓
full manual stress test after conversational layer integration

Eventual full test:
- normal voice task
- status query during task
- clarification
- confirmation
- permission request
- cancellation
- repeated cancellation
- new task after cancellation
- hidden panel while task runs
- reopen panel
- stale callback protection
- ElevenLabs acknowledgement
- Apple fallback
- Emergency Stop
- 10+ sequential conversations
- long-running task
- Hermes failure
- app shutdown

## 27. NON-NEGOTIABLE RULES

1. Do not modify Hermes itself unless explicitly approved.
2. Do not invent Hermes capabilities.
3. Do not assume Hermes provides real-time progress.
4. Do not fabricate progress percentages.
5. Do not globally kill Hermes processes.
6. Only cancel Roger-owned Hermes processes.
7. Do not weaken generation UUID protection.
8. Do not merge Task UUID, Generation UUID, and Hermes Session ID.
9. Do not let stale callbacks mutate new tasks.
10. Do not let TTS acknowledgement block Hermes execution.
11. Do not make the floating panel own task lifecycle.
12. Do not redesign Listening UI during backend/task phases.
13. Do not rewrite the working architecture.
14. Do not implement multiple future phases in one prompt.
15. Every phase ends with a hard stop and review.
16. Natural Roger responses should be first-person.
17. Roger should feel like an assistant, not a terminal wrapper.
18. Prefer truthful high-level status over fabricated progress.
19. Keep voice primary.
20. Preserve existing working functionality before adding new functionality.

## 28. CENTRAL PRODUCT PHILOSOPHY

The goal is not:

"Make a UI around Hermes."

The goal is:

> Build Roger as a native macOS conversational operating layer around Hermes.

Hermes is the execution brain.

Roger provides:
- presence
- voice
- context
- conversation
- task lifecycle
- status
- safety
- interruption
- permissions
- personality
- visual interaction

The user should be able to say:

"Roger, do this."

and feel:

"Roger is handling it."

rather than:

"I sent a command to Hermes and I'm waiting for a terminal response."

## 29. CANONICAL CURRENT STATUS

As of 2026-08-18:

Roger is stable through Phase A.

Phase 0: COMPLETE
Phase A: COMPLETE / APPROVED
Phase B: NEXT

Do not skip directly to TaskManager or conversational routing.

First establish the asynchronous Hermes transport boundary using the empirically verified Hermes CLI behavior.

Then review before Phase C.

## 30. INSTRUCTIONS TO FUTURE AI AGENTS

When working on Roger:

FIRST:
Inspect the current codebase and this context.

SECOND:
Identify the current phase.

THIRD:
Respect protected systems and completed phases.

FOURTH:
Use the empirical Hermes audit as the source of truth for Hermes behavior.

FIFTH:
Make the smallest safe change required for the current phase.

SIXTH:
Run relevant tests.

SEVENTH:
Report exactly what changed and what was verified.

EIGHTH:
STOP at the phase boundary.

Never assume more implementation is better.

Roger is being built as a long-lived product.

Preserve the working foundation.
