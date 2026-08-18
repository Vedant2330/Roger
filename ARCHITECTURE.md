# Roger — Architecture & Planning Document v3

## 1. Executive Summary

Roger is a native macOS application that provides instant access to Hermes Agent through a floating overlay interface. Press a global hotkey, type or speak a request, and Roger sends it to Hermes for processing, displaying live progress and final results.

**Architecture Principle**: Roger is the thin interface layer. Hermes is the intelligence layer. Roger does not duplicate Hermes functionality.

**Key Finding**: After investigating Hermes Platform Adapters, WebSocket/Gateway, and CLI architectures, the CLI integration (`hermes chat -q "query" --quiet`) is the correct architectural foundation for Roger. It is the only mechanism designed for standalone applications that interface with Hermes without requiring the dashboard to run as a dependency.

**Final Decision**: Roger uses Hermes CLI as its primary and long-term integration architecture. This is not a temporary POC—it is the correct architectural choice for a native macOS interface to Hermes.

---

## 2. Product Definition

### Core Value Proposition

Roger provides instant access to Hermes Agent capabilities through a native macOS interface:

- Global hotkey activation (⌥ Space)
- Floating overlay window
- Text and voice input
- Real-time response display
- Optional voice output
- Seamless macOS integration

### What Roger Is

Roger is:
- A native macOS application (Swift + SwiftUI + AppKit)
- A thin client around Hermes Agent
- An interface layer, not an intelligence layer
- A macOS-native experience

### What Roger Is NOT

Roger is NOT:
- An AI/agent system
- A replacement for Hermes
- A duplicate of Hermes functionality
- A dashboard or analytics tool
- A full-featured chat application

---

## 3. MVP Scope

### v0.1 Definition of Done

Roger v0.1 is complete when:

I can be anywhere on my Mac, press ⌥ Space, type or speak a request, and Roger reliably sends it to my existing Hermes agent and shows me what Hermes is doing and the final result.

### Examples

- "Open VS Code."
- "Check my Sentinel project."
- "Search the web for today's robotics news."
- "Run the backend."
- "Check Git status."
- "Create a file."

The actual capabilities come from Hermes. Roger's job is to make accessing those capabilities effortless.

### v0.1 Features

- Global hotkey (⌥ Space)
- Floating overlay window
- Text input (primary)
- Voice input (optional, if easy to integrate)
- Text response display
- Menu bar presence

### v0.1 Non-Goals

- Complex voice pipeline (TTS is optional)
- Advanced streaming visualization
- Tool activity details
- Approval UI (respect Hermes' existing system)
- Process management (just check availability)
- Conversation history
- Multiple sessions
- Custom AI/agent logic

---

## 4. Non-Goals

The following are explicitly NOT part of Roger's scope:

- LLM reasoning
- Agent planning
- Memory system
- Skills framework
- Web intelligence
- Terminal intelligence
- Tool execution framework
- Autonomous agent logic
- Custom AI backend
- Android/iOS clients
- Complex automation system
- Dashboard/analytics

These capabilities remain Hermes' responsibility.

---

## 5. Hermes Integration Investigation

### Integration Mechanisms Investigated

| Mechanism | Source | Status |
|-----------|--------|--------|
| Platform Adapter | `gateway/platforms/`, `gateway/platform_registry.py` | VERIFIED |
| WebSocket API | `tui_gateway/ws.py`, `hermes_cli/web_server.py` | VERIFIED |
| CLI mode | `hermes chat --help` | VERIFIED |

### Option A — Platform Adapter Architecture

**Verified Architecture:**

```
Roger.app
    ↓
Roger local transport
    ↓
Roger Hermes Platform Adapter
    ↓
Hermes Gateway
    ↓
Hermes Agent
```

**Investigation Findings:**

1. **Platform Adapter Interface**: `gateway/platforms/base.py` defines `BasePlatformAdapter` with methods: `connect()`, `disconnect()`, `send()`, `send_typing()`, `send_image()`, `get_chat_info()`
2. **Plugin System**: `gateway/platform_registry.py` allows plugins to register adapters via `ctx.register_platform()`
3. **Registration**: Adapters register with `PlatformEntry` containing factory functions, validation, and configuration
4. **Inbound Messages**: Adapters receive messages via platform-specific mechanisms (webhooks, polling, etc.) and call `self.handle_message(event)` to dispatch to the gateway
5. **Outbound Messages**: Adapters implement `send()` methods to deliver responses
6. **Sessions**: Sessions are managed by the gateway, not the adapter
7. **Platform Identity**: Each adapter has a `Platform` enum value
8. **Approvals**: Adapters can implement `send_exec_approval()` for interactive buttons
9. **Streaming**: Not directly supported; adapters receive complete messages
10. **Custom Desktop**: No built-in support for desktop applications
11. **Installation**: Adapters must be installed as plugins in `~/.hermes/plugins/`
12. **Third-Party**: Designed for community/third-party messaging platforms
13. **Stability**: Plugin API appears stable with versioning
14. **Desktop Suitability**: Poor—adapters are designed for messaging platforms that run within the gateway process, not standalone applications

**Key Limitation**: Platform Adapters are designed for messaging platforms (Telegram, Discord, WhatsApp) that:
- Run as part of the Hermes gateway process
- Receive messages from external sources (webhooks, polling)
- Don't require a separate application to launch them
- Don't need to be independent of the gateway

Roger is a standalone macOS application that must launch independently of the gateway. Platform Adapters are not designed for this use case.

**Conclusion**: Platform Adapter is NOT suitable for Roger.

---

### Option B — WebSocket/Gateway Architecture

**Verified Architecture:**

```
Roger.app
    ↓
WebSocket to ws://localhost:9119/api/ws
    ↓
JSON-RPC messages
    ↓
Events (message.delta, tool.*, etc.)
    ↓
Roger displays
```

**Investigation Findings:**

1. **WebSocket Endpoint**: `/api/ws` exists in `hermes_cli/web_server.py:11518`
2. **Protocol**: JSON-RPC 2.0 over WebSocket (newline-delimited)
3. **Authentication**: Ticket-based or internal credentials (complex)
4. **Dashboard Dependency**: Requires `hermes dashboard` to be running on port 9119
5. **Session Management**: Supports `session.create`, `session.resume`, `session.list`
6. **Streaming**: Supports `message.delta` events for streaming responses
7. **Tool Events**: Supports `tool.started`, `tool.completed` events
8. **Approval Events**: Supports `approval.request` events
9. **Reconnection**: Not well-documented; complex behavior
10. **External Clients**: Designed for the dashboard's embedded chat, not external applications
11. **API Stability**: No versioning or stability guarantees documented

**Key Limitation**: The WebSocket endpoint requires the dashboard to be running:
- Must launch `hermes dashboard` before Roger can connect
- Authentication is complex (ticket-based, internal credentials)
- Not designed for external clients; designed for the dashboard's embedded chat
- No official documentation for external WebSocket clients

**Conclusion**: WebSocket/Gateway is NOT suitable for Roger as the primary architecture because it requires the dashboard as a dependency.

---

### Option C — CLI Architecture

**Verified Architecture:**

```
Roger.app
    ↓
Process("/path/to/hermes", ["chat", "-q", "request", "--quiet"])
    ↓
Hermes CLI
    ↓
Response text
    ↓
Roger displays
```

**Investigation Findings:**

1. **Command Syntax**: `hermes chat -q "query" --quiet`
2. **Quiet Mode**: `-Q, --quiet` suppresses banner, spinner, tool previews; outputs only final response and session info
3. **Session Resume**: `--resume SESSION_ID` resumes a previous session
4. **Session Continue**: `--continue [SESSION_NAME]` resumes by name or most recent
5. **Source Tag**: `--source SOURCE` tags session source (default: cli)
6. **Error Behavior**: Exit code 0 on success, non-zero on failure
7. **Response Format**: Plain text response with session info
8. **Process Overhead**: Each request launches a new process, but session state is preserved via `--resume`
9. **Long-Running Tasks**: CLI blocks until completion, but supports `--max-turns` limit
10. **Approvals**: CLI mode doesn't expose approval prompts; commands may fail or block
11. **Streaming**: Not supported; only final response
12. **Tool Visibility**: Not supported; only final response
13. **Programmatic Use**: Designed for programmatic use with quiet mode

**Key Advantages**:
- Simple, stable, no additional setup required
- No dashboard dependency
- No complex authentication
- Supports session continuity with `--resume`
- Designed for programmatic external use (quiet mode)
- Works independently of the gateway
- Can be launched from any macOS application

**Key Limitations**:
- No real-time streaming
- No tool activity notifications
- No approval prompts (blocking)

**Conclusion**: CLI is the correct architecture for Roger because:
- It is designed for standalone applications that interface with Hermes
- It doesn't require the dashboard or gateway to be running
- It supports session continuity
- It is simple and stable
- It is the only mechanism that works independently

---

## 6. Final Hermes Integration Decision

### Final Decision

**Roger uses Hermes CLI as its primary and long-term integration architecture.**

### Why CLI Wins

1. **Designed for Standalone Applications**: The CLI is the only mechanism designed for applications that launch Hermes independently
2. **No Dashboard Dependency**: Roger doesn't need the dashboard running
3. **Simple Authentication**: No complex ticket-based auth; just launch the process
4. **Session Continuity**: `--resume` flag preserves session state across requests
5. **Programmatic Use**: Quiet mode is designed for external clients
6. **Stability**: CLI interface is stable and well-documented
7. **Low Complexity**: No WebSocket servers, no authentication tokens, no dashboard management

### Why Platform Adapter Loses

Platform Adapters are designed for messaging platforms that run within the Hermes gateway process. Roger is a standalone macOS application that must launch independently. The Platform Adapter architecture is not designed for this use case.

### Why WebSocket/Gateway Loses

The WebSocket endpoint requires the dashboard to be running on port 9119. This creates an unnecessary dependency for a standalone macOS application. The authentication is complex (ticket-based), and there are no official guarantees for external clients.

### CLI Limitations and Mitigations

| Limitation | Mitigation |
|------------|------------|
| No streaming | Show "Processing..." indicator; display complete response |
| No tool activity | Show generic progress indicator |
| No approval prompts | Handle CLI failures gracefully; document limitation |

---

## 7. Detailed Hermes Architecture

### CLI Integration

```
Roger.app
    ↓
HermesCLI (Process management)
    ↓
Process("/path/to/hermes", ["chat", "-q", "query", "--quiet", "--resume", session_id])
    ↓
Hermes Agent
    ↓
Response text (stdout)
    ↓
HermesCLI (Parse response)
    ↓
RogerEvent (internal abstraction)
    ↓
AppState (state machine)
    ↓
SwiftUI (UI updates)
```

### Hermes Executable Location

Roger must locate the Hermes executable dynamically:

**Strategy:**
1. Check `~/.local/bin/hermes` (primary location)
2. Check `which hermes` (PATH lookup)
3. Check common installation paths
4. Allow user configuration via UserDefaults

**Implementation:**
```swift
class HermesLocator {
    static func findHermes() -> URL? {
        // 1. Check primary location
        let primaryPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/hermes")
        if FileManager.default.isExecutableFile(atPath: primaryPath.path) {
            return primaryPath
        }
        
        // 2. Check PATH
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            let paths = path.components(separatedBy: ":")
            for path in paths {
                let hermesPath = URL(fileURLWithPath: path)
                    .appendingPathComponent("hermes")
                if FileManager.default.isExecutableFile(atPath: hermesPath.path) {
                    return hermesPath
                }
            }
        }
        
        // 3. Check common paths
        let commonPaths = [
            "/usr/local/bin/hermes",
            "/opt/homebrew/bin/hermes",
            "\(NSHomeDirectory())/.hermes/bin/hermes"
        ]
        for path in commonPaths {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        
        return nil
    }
}
```

---

## 8. Roger ↔ Hermes Transport

### Transport Mechanism

Roger communicates with Hermes via **process execution**:

1. Roger launches `hermes chat -q "query" --quiet --resume session_id`
2. Roger captures stdout (response text)
3. Roger parses response and maps to `RogerEvent`
4. Roger updates UI based on `RogerEvent`

### Request Format

```swift
struct HermesRequest {
    let query: String
    let sessionId: String?
    let model: String?
    let provider: String?
    let toolsets: [String]?
    let skills: [String]?
    let maxYolo: Bool
    let quiet: Bool
}
```

### Response Format

```swift
struct HermesResponse {
    let text: String
    let sessionId: String?
    let exitCode: Int32
    let error: String?
}
```

### Session Management

Roger maintains session state:

```swift
class SessionManager {
    private var currentSessionId: String?
    
    func sendRequest(_ query: String) async throws -> HermesResponse {
        var arguments = ["chat", "-q", query, "--quiet", "--source", "roger"]
        
        if let sessionId = currentSessionId {
            arguments.append(contentsOf: ["--resume", sessionId])
        }
        
        let process = Process()
        process.executableURL = HermesLocator.findHermes()
        process.arguments = arguments
        
        // Capture output
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let response = String(data: data, encoding: .utf8) ?? ""
        
        // Parse session ID from response if present
        if let newSessionId = parseSessionId(from: response) {
            currentSessionId = newSessionId
        }
        
        return HermesResponse(
            text: response,
            sessionId: currentSessionId,
            exitCode: process.terminationStatus,
            error: process.terminationStatus != 0 ? response : nil
        )
    }
    
    private func parseSessionId(from response: String) -> String? {
        // Parse session ID from response if present
        // Implementation depends on actual response format
        return nil
    }
}
```

---

## 9. Responsibility Boundaries

### Roger's Responsibilities

- Global hotkey detection
- Floating overlay window management
- Text input handling
- Voice input (optional)
- Displaying Hermes responses
- Menu bar presence
- Session state management
- Error handling and recovery

### Hermes's Responsibilities

- Agent reasoning
- Memory system
- Skills framework
- Tool execution
- Web intelligence
- Terminal intelligence
- Autonomous agent logic
- Model selection
- Authorization and approvals

### Boundary Rule

Roger MUST NOT:
- Implement any agent reasoning
- Access or modify Hermes memory
- Execute tools independently
- Create custom skills
- Implement web intelligence
- Implement terminal intelligence
- Bypass approval mechanisms
- Select runtime models

---

## 10. macOS Application Architecture

### Application Type

**Menu Bar Application** with floating window.

**Rationale:**
- Minimal dock presence
- Always accessible
- Non-intrusive
- Standard for utility apps

### Window Architecture

**NSPanel** (recommended over NSWindow)

**Why NSPanel:**
- Can appear above other windows
- Doesn't steal focus from other apps
- Can be set as floating panel
- Better for overlay behavior
- Standard for utility panels

**SwiftUI/AppKit Boundary:**

```
SwiftUI
  ↓
Content/UI (Views, state management)
  ↓
AppKit
  ↓
NSPanel (window lifecycle, floating behavior)
NSStatusBar (menu bar)
Global Hotkey (Carbon API)
```

**Implementation Notes:**
- Use SwiftUI for all UI content
- Use AppKit for NSPanel creation and management
- Use Carbon API for global hotkeys
- Use AppKit for menu bar integration

### Window Behavior

**Position:**
- Centered on screen initially
- Remember last position (UserDefaults)
- Multi-display support

**Animation:**
- Fade in/out (0.2s)
- Smooth transitions between states

**Keyboard:**
- Escape to dismiss
- Return to submit text
- Standard text editing shortcuts

---

## 11. Global Hotkey Architecture

### Research Summary

**Options Investigated:**

1. **Carbon Event Hot Keys**
   - Traditional approach for global hotkeys
   - Works reliably across all apps
   - No accessibility permissions required
   - Deprecated but still functional
   - No modern replacement from Apple

2. **AppKit NSEvent**
   - Can monitor global events
   - Requires accessibility permissions
   - More complex setup
   - May not work in all contexts

3. **Third-Party Libraries**
   - MASShortcut (maintained, uses Carbon)
   - HotKey (Swift wrapper around Carbon)
   - These wrap Carbon, so same underlying mechanism

### Recommendation

**Use Carbon API directly or via a lightweight wrapper.**

**Rationale:**
1. **Most reliable**: Only proven way to register global hotkeys
2. **No permissions**: Doesn't require accessibility permissions
3. **Works everywhere**: Functions in all applications
4. **Simple**: Straightforward implementation

**Implementation:**

```swift
import Carbon

class HotkeyManager {
    var hotkeyRef: EventHotKeyRef?
    
    func registerHotkey() {
        var hotkeyID = EventHotKeyID()
        hotkeyID.signature = OSType(0x52475221) // "RGR!" 
        hotkeyID.id = 1
        
        // ⌥ Space
        let modifiers: UInt32 = UInt32(optionKey)
        let keyCode: UInt32 = UInt32(kVK_Space)
        
        RegisterEventHotKey(keyCode, modifiers, hotkeyID, GetEventDispatcherTarget(), 0, &hotkeyRef)
        
        // Install event handler
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), hotkeyHandler, 1, &eventSpec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}
```

**Permissions Required:**
- None (Carbon API doesn't require accessibility permissions)

**Hotkey Conflicts:**
- ⌥ Space conflicts with Spotlight on some systems
- Provide configuration option to change hotkey
- Detect conflicts at registration time

**Press vs Hold:**
- MVP: Press to toggle (show/hide Roger)
- Future: Hold for push-to-talk (optional)

---

## 12. UI Architecture

### State Model

```
INACTIVE
   ↓ (Hotkey)
ACTIVATED
   ↓ (User input)
INPUT
 ├── TEXT (text input field)
 └── LISTENING (voice input)
       ↓ (Submit)
    SUBMITTED
       ↓ (Processing starts)
    THINKING
       ↓ (Task in progress)
    WORKING
       ↓ (Task complete)
   RESPONSE
       ↓ (Timeout/Escape)
    INACTIVE

ANY STATE
   ↓ (Error)
ERROR
   ↓ (Recover/Dismiss)
INACTIVE
```

### State Descriptions

**INACTIVE**
- Roger window hidden
- Menu bar icon visible
- Hotkey active

**ACTIVATED**
- Roger window visible
- Text input field focused
- Ready for user input

**INPUT (TEXT)**
- Text input active
- User typing
- Return to submit

**INPUT (LISTENING)**
- Voice input active
- Microphone capturing
- Speech-to-text transcribing
- Silence detection active

**SUBMITTED**
- Request sent to Hermes
- Waiting for response
- Loading indicator

**THINKING**
- Hermes processing request
- Thinking indicator
- No user input accepted

**WORKING**
- Hermes executing task
- Progress indicator
- May show tool activity (future)

**RESPONSE**
- Hermes response received
- Displaying result
- Auto-dismiss after timeout
- Escape to dismiss immediately

**ERROR**
- Error occurred
- Error message displayed
- Recovery action available
- Escape to dismiss

### State Transitions

```swift
enum AppState {
    case inactive
    case activated
    case inputText
    case inputListening
    case submitted
    case thinking
    case working
    case response(String)
    case error(String)
    
    func transition(to newState: AppState) -> Bool {
        // Define valid transitions
        switch (self, newState) {
        case (.inactive, .activated):
            return true
        case (.activated, .inputText), (.activated, .inputListening):
            return true
        case (.inputText, .submitted), (.inputListening, .submitted):
            return true
        case (.submitted, .thinking):
            return true
        case (.thinking, .working):
            return true
        case (.working, .response):
            return true
        case (.response, .inactive):
            return true
        case (_, .error):
            return true // Any state can error
        case (.error, .inactive):
            return true
        default:
            return false
        }
    }
}
```

---

## 13. Event/Streaming Architecture

### Roger-Side Event Model

Roger defines its own internal event abstraction, independent of Hermes protocol details:

```swift
enum RogerEvent {
    // Response events
    case responseStarted
    case responseDelta(text: String)
    case responseCompleted
    
    // Tool events
    case toolStarted(name: String)
    case toolProgress(info: String)
    case toolCompleted(name: String)
    
    // User interaction events
    case approvalRequired(command: String)
    case clarificationRequired(question: String)
    
    // Status events
    case taskCompleted
    case error(message: String)
    
    // Unknown
    case unknown(type: String)
}
```

### Hermes Adapter Pattern

```
Hermes CLI Response (actual output)
    ↓
HermesAdapter (translates to RogerEvent)
    ↓
RogerEvent (internal abstraction)
    ↓
AppState (state machine)
    ↓
SwiftUI (UI updates)
```

### Implementation for CLI Integration

For v0.1 with CLI integration:
- No real-time events (only final response)
- RogerEvent.responseCompleted when CLI returns
- RogerEvent.error on failure

```swift
class HermesAdapter {
    func processResponse(_ response: HermesResponse) -> [RogerEvent] {
        var events: [RogerEvent] = []
        
        if let error = response.error {
            events.append(.error(message: error))
        } else {
            events.append(.responseStarted)
            events.append(.responseCompleted)
        }
        
        return events
    }
}
```

---

## 14. Voice Architecture

### Voice Pipeline (Optional for v0.1)

```
Microphone
    ↓
Voice Activity Detection
    ↓
Speech-to-Text (Apple Speech)
    ↓
Text to Hermes
    ↓
Response from Hermes
    ↓
Text Display
    ↓
Text-to-Speech (Optional, v0.2)
```

### Components

**1. Microphone Capture**
- AVAudioEngine for audio capture
- Audio level monitoring
- Voice activity detection

**2. Speech-to-Text**
- Apple Speech Framework (built-in, free)
- Real-time transcription
- No external dependencies

**3. Voice Activity Detection**
- Audio level threshold
- Silence duration detection
- Automatic stop after silence

**4. Text-to-Speech (v0.2)**
- Apple Speech Framework
- Optional integration
- Not required for v0.1

### MVP Voice Strategy

For v0.1:
- Text input is primary
- Voice input is optional (if easy to integrate)
- TTS is not required

For v0.2:
- Add TTS if Hermes provides a good path
- Improve voice pipeline

---

## 15. Security & Approval Architecture

### Core Principle

**Hermes owns agent authorization/security policy. Roger owns the user-facing approval experience.**

### v0.1 Approach

For v0.1 with CLI integration:
- CLI mode doesn't expose approval prompts
- If a command requires approval, CLI may fail or block
- Roger should handle CLI failures gracefully

### Approval Flow (v0.2+)

When Hermes exposes approval events in CLI mode:
- Roger receives approval requirement from Hermes
- Display approval UI to user
- Send user's decision back to Hermes
- Do NOT create independent command classification

### Security Rules

1. Roger must not bypass Hermes' approval mechanisms
2. Roger must not create independent command classification
3. Roger should respect Hermes' security policy
4. Roger should display Hermes' approval prompts in a native macOS way

---

## 16. Hermes Lifecycle

### v0.1 Process Management

**Simple approach:**

```
Roger launches
  ↓
Check if Hermes is available
  ↓
If available:
  connect and use
  ↓
If unavailable:
  show "Hermes unavailable" state
```

**Implementation:**

```swift
class HermesManager {
    func checkAvailability() async -> Bool {
        let hermesURL = HermesLocator.findHermes()
        guard let url = hermesURL else { return false }
        
        let process = Process()
        process.executableURL = url
        process.arguments = ["--version"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
```

### v0.2+ Enhancements

- Auto-reconnect on disconnect
- Start Hermes if not running (if possible)
- Background monitoring
- Launch at login

---

## 17. Local State

### State Storage Philosophy

**In-Memory (No Persistence):**
- Current app state
- Hermes connection status
- Current session
- Voice state

**UserDefaults:**
- Hotkey configuration
- UI preferences (window position, size)
- Voice settings (if enabled)
- Hermes executable path (if configured)

**Keychain:**
- Session tokens (if needed)
- API keys (if needed)

**NOT stored locally:**
- Agent memory (Hermes owns this)
- Conversation history (Hermes owns this)
- Skills (Hermes owns this)

### Implementation

```swift
class RogerState: ObservableObject {
    // In-memory state
    @Published var appState: AppState = .inactive
    @Published var hermesAvailable: Bool = false
    @Published var currentResponse: String = ""
    @Published var isProcessing: Bool = false
    
    // UserDefaults (persisted)
    @AppStorage("hotkeyOption") var hotkeyOption: String = "optionSpace"
    @AppStorage("windowPositionX") var windowPositionX: Double = 0
    @AppStorage("windowPositionY") var windowPositionY: Double = 0
    @AppStorage("voiceEnabled") var voiceEnabled: Bool = false
    @AppStorage("hermesPath") var hermesPath: String = ""
}
```

---

## 18. Repository Structure

### MVP Structure

```
Roger/
├── App/
│   ├── RogerApp.swift          # App entry point
│   ├── AppDelegate.swift       # Menu bar, lifecycle
│   └── Info.plist
├── Core/
│   ├── StateMachine.swift      # App state management
│   └── Constants.swift         # App constants
├── Hermes/
│   ├── HermesCLI.swift         # CLI integration
│   ├── HermesAdapter.swift     # Abstraction layer
│   ├── HermesLocator.swift     # Find Hermes executable
│   └── RogerEvent.swift        # Internal events
├── Hotkey/
│   └── HotkeyManager.swift     # Global hotkey (Carbon)
├── UI/
│   ├── Views/
│   │   ├── RogerWindow.swift   # Floating window (NSPanel)
│   │   ├── ContentView.swift   # Main UI
│   │   ├── IdleView.swift      # Idle state
│   │   ├── InputView.swift     # Text input
│   │   ├── ProcessingView.swift # Processing state
│   │   └── ResponseView.swift  # Response display
│   └── Styles/
│       └── RogerStyle.swift    # Styling
├── Services/
│   └── PreferencesManager.swift # UserDefaults
├── Resources/
│   └── Assets.xcassets
├── Tests/
│   ├── HermesCLITests.swift
│   ├── StateMachineTests.swift
│   └── HotkeyTests.swift
├── Roger.xcodeproj
├── README.md
└── ARCHITECTURE.md
```

### What's NOT Included (Yet)

- Voice/ directory (v0.2)
- Approval UI (v0.2)
- Streaming visualization (v0.2)
- Process management (v0.2)
- Multiple files per feature (split when complexity warrants)

---

## 19. Error Handling

### Error Categories (MVP)

**Hermes Errors:**
- `unavailable` - Hermes not installed or not found
- `connectionFailed` - CLI execution failed
- `requestFailed` - Request to Hermes failed
- `timeout` - Request took too long
- `protocolError` - Unexpected response format

**Voice Errors (if implemented):**
- `microphoneDenied` - Permission denied
- `sttFailed` - Speech recognition failed
- `audioFailed` - Audio capture failed

**UI Errors:**
- `hotkeyFailed` - Global hotkey registration failed
- `windowFailed` - Window creation failed

### Error Handling Strategy

Every error should have:
1. User-friendly message
2. Recovery action (if applicable)

**Examples:**

```swift
enum RogerError: Error {
    case hermesUnavailable
    case requestFailed(String)
    case hotkeyFailed
    case windowFailed
    
    var userMessage: String {
        switch self {
        case .hermesUnavailable:
            return "Hermes is not available. Please install Hermes."
        case .requestFailed(let reason):
            return "Request failed: \(reason)"
        case .hotkeyFailed:
            return "Failed to register global hotkey."
        case .windowFailed:
            return "Failed to create window."
        }
    }
    
    var recoveryAction: String? {
        switch self {
        case .hermesUnavailable:
            return "Install Hermes"
        case .requestFailed:
            return "Try Again"
        case .hotkeyFailed:
            return "Change Hotkey"
        case .windowFailed:
            return "Restart Roger"
        }
    }
}
```

### Error Display

- Show error message in Roger window
- Provide recovery action button
- Auto-dismiss after timeout
- Escape to dismiss immediately

---

## 20. Testing Strategy

### Testing Priority

**First (M0):**
- Hermes CLI integration works
- Can send request and receive response

**Then (M1-M4):**
- Hotkey registration and trigger
- Window creation and display
- Text input and submission
- State machine transitions

**Then (M5-M7):**
- Voice input (if implemented)
- Streaming (if implemented)
- Tool events (if implemented)

**Finally (M8-M10):**
- Error handling
- Edge cases
- Performance
- Accessibility

### Unit Tests

**Hermes CLI Tests:**
```swift
class HermesCLITests: XCTestCase {
    func testSendRequest() async throws {
        let hermes = HermesCLI()
        let response = try await hermes.sendRequest("Say hello")
        XCTAssertFalse(response.text.isEmpty)
    }
    
    func testHermesAvailable() async {
        let hermes = HermesCLI()
        let available = await hermes.checkAvailability()
        XCTAssertTrue(available)
    }
}
```

**StateMachine Tests:**
```swift
class StateMachineTests: XCTestCase {
    func testStateTransitions() {
        let stateMachine = StateMachine()
        XCTAssertEqual(stateMachine.currentState, .inactive)
        
        XCTAssertTrue(stateMachine.transition(to: .activated))
        XCTAssertEqual(stateMachine.currentState, .activated)
        
        XCTAssertTrue(stateMachine.transition(to: .inputText))
        XCTAssertEqual(stateMachine.currentState, .inputText)
    }
}
```

### Integration Tests

**Roger ↔ Hermes:**
```swift
class RogerHermesIntegrationTests: XCTestCase {
    func testEndToEnd() async throws {
        let hermes = HermesCLI()
        let response = try await hermes.sendRequest("What is 2 + 2?")
        XCTAssertTrue(response.text.contains("4"))
    }
}
```

### Manual Tests

**Test Matrix:**
- Hotkey works in VS Code
- Hotkey works in Chrome
- Hotkey works in Terminal
- Hotkey works in Finder
- Window appears correctly
- Text input works
- Response displays
- Error handling works

---

## 21. Development Milestones

### M0 — Hermes Verification / Proof of Concept

**Objective:** Verify Hermes integration works as expected.

**Dependencies:** None

**Components:**
- HermesCLI.swift (minimal)
- Test script

**Implementation Notes:**
- Create minimal test script
- Verify `hermes chat -q "test" --quiet` works
- Verify response format
- Document actual behavior

**Acceptance Criteria:**
- [ ] Hermes CLI is accessible
- [ ] Quiet mode works
- [ ] Response can be parsed
- [ ] No major issues discovered

**Risks:**
- Hermes not installed
- CLI behavior differs from documentation

**Tests:**
- CLI test script passes
- Response is parseable

---

### M1 — Native Roger Shell

**Objective:** Create basic app structure with menu bar and floating window.

**Dependencies:** M0

**Components:**
- RogerApp.swift
- AppDelegate.swift
- RogerWindow.swift
- ContentView.swift

**Implementation Notes:**
- SwiftUI app with NSPanel
- Menu bar icon
- Floating window (300x200pt)
- Basic styling

**Acceptance Criteria:**
- [ ] App launches as menu bar app
- [ ] Window appears on menu bar click
- [ ] Window can be dismissed with Escape
- [ ] Window stays above other apps
- [ ] Basic styling applied

**Risks:**
- NSPanel focus issues
- Multi-display behavior

**Tests:**
- App launches correctly
- Window appears/disappears
- Window stays on top

---

### M2 — Global Hotkey

**Objective:** Implement global hotkey to toggle Roger window.

**Dependencies:** M1

**Components:**
- HotkeyManager.swift

**Implementation Notes:**
- Carbon API for global hotkey
- ⌥ Space as default
- Toggle window visibility

**Acceptance Criteria:**
- [ ] ⌥ Space registers globally
- [ ] Hotkey toggles window visibility
- [ ] Works in VS Code, Chrome, Terminal, Finder
- [ ] No conflicts with other shortcuts

**Risks:**
- Hotkey conflicts
- Carbon API deprecation

**Tests:**
- Hotkey works in all test apps
- No conflicts detected

---

### M3 — Hermes Connector

**Objective:** Connect to Hermes via CLI.

**Dependencies:** M0

**Components:**
- HermesCLI.swift
- HermesAdapter.swift
- RogerEvent.swift
- HermesLocator.swift

**Implementation Notes:**
- CLI integration with quiet mode
- Parse response
- Map to RogerEvent
- Locate Hermes executable

**Acceptance Criteria:**
- [ ] Can send request via CLI
- [ ] Can receive response
- [ ] Response is parseable
- [ ] Error handling works
- [ ] Hermes executable located automatically

**Risks:**
- CLI behavior changes
- Response format changes

**Tests:**
- CLI integration works
- Response parsing works

---

### M4 — Text MVP

**Objective:** Complete text input flow: hotkey → type → Hermes → response.

**Dependencies:** M1, M2, M3

**Components:**
- InputView.swift
- ProcessingView.swift
- ResponseView.swift
- StateMachine.swift

**Implementation Notes:**
- Text input field
- Submit with Return
- Show processing state
- Display response
- State machine transitions

**Acceptance Criteria:**
- [ ] Text input accepts input
- [ ] Submit works with Return
- [ ] Processing state displays
- [ ] Response displays correctly
- [ ] State transitions work

**Risks:**
- Input focus issues
- State machine edge cases

**Tests:**
- Text input works
- State transitions correctly
- Response displays

---

### M5 — Voice Input (Optional)

**Objective:** Implement voice input if feasible.

**Dependencies:** M4

**Components:**
- VoiceManager.swift
- SpeechRecognizer.swift

**Implementation Notes:**
- Apple Speech Framework
- Optional feature
- Fall back to text if fails

**Acceptance Criteria:**
- [ ] Microphone captures audio (if implemented)
- [ ] Speech-to-text transcribes (if implemented)
- [ ] Text sent to Hermes (if implemented)
- [ ] Falls back to text input (if voice fails)

**Risks:**
- Speech recognition accuracy
- Microphone permissions
- Complexity not worth it for MVP

**Tests:**
- Voice input works (if implemented)
- Fallback to text works

---

### M6 — Voice Output (v0.2)

**Objective:** Add TTS if Hermes provides good path.

**Dependencies:** M4, M5

**Components:**
- SpeechSynthesizer.swift

**Implementation Notes:**
- Apple Speech Framework or Hermes TTS
- Optional feature
- Not required for v0.1

**Acceptance Criteria:**
- [ ] TTS speaks response (if implemented)
- [ ] Can be disabled (if implemented)

**Risks:**
- TTS quality
- Complexity not worth it for MVP

**Tests:**
- TTS works (if implemented)

---

### M7 — Hermes Lifecycle (v0.2)

**Objective:** Improve Hermes connection management.

**Dependencies:** M4

**Components:**
- HermesManager.swift (enhanced)

**Implementation Notes:**
- Auto-reconnect (if needed)
- Start Hermes if not running (if possible)
- Background monitoring

**Acceptance Criteria:**
- [ ] Reconnection works (if implemented)
- [ ] Process management works (if implemented)

**Risks:**
- Process management complexity
- Platform-specific issues

**Tests:**
- Reconnection works (if implemented)

---

### M8 — Permissions + Approval UX (v0.2)

**Objective:** Handle permissions and approvals properly.

**Dependencies:** M4

**Components:**
- PermissionManager.swift
- ApprovalView.swift

**Implementation Notes:**
- Request permissions when needed
- Display Hermes approval prompts
- Send user decisions back

**Acceptance Criteria:**
- [ ] Permissions requested correctly
- [ ] Approval prompts display (if supported)
- [ ] User can approve/deny (if supported)

**Risks:**
- Permission timing
- Security vulnerabilities

**Tests:**
- Permissions work
- Approval UI works (if implemented)

---

### M9 — UI Polish (v0.2)

**Objective:** Refine UI, animations, and overall experience.

**Dependencies:** All previous milestones

**Components:**
- All UI files
- RogerStyle.swift

**Implementation Notes:**
- Smooth animations
- Consistent styling
- Accessibility support
- Performance optimization

**Acceptance Criteria:**
- [ ] Animations smooth
- [ ] Visual design consistent
- [ ] Accessibility support
- [ ] Performance acceptable

**Risks:**
- Performance issues
- Accessibility gaps

**Tests:**
- Animations smooth
- Visual design consistent
- Accessibility works

---

### M10 — Roger v0.1 Release

**Objective:** Stable personal-use build.

**Dependencies:** M1-M4 (minimum)

**Components:**
- All v0.1 components

**Implementation Notes:**
- Bug fixes
- Stability improvements
- Documentation
- Packaging

**Acceptance Criteria:**
- [ ] All v0.1 features work
- [ ] No crashes
- [ ] No major bugs
- [ ] Ready for personal use

**Risks:**
- Edge cases
- Platform-specific issues

**Tests:**
- All manual tests pass
- No crashes in normal use

---

## 22. Risks & Mitigations

### Technical Risks

**1. Carbon API Deprecation**
- **Risk**: Apple may remove Carbon APIs in future macOS versions
- **Mitigation**: Monitor macOS releases; consider alternative (Accessibility APIs)
- **Impact**: High - global hotkey is core feature
- **Likelihood**: Low for next 3-5 years

**2. CLI Behavior Changes**
- **Risk**: Hermes CLI may change in future versions
- **Mitigation**: Pin Hermes version, test before upgrading
- **Impact**: Medium - affects integration
- **Likelihood**: Medium

**3. Speech Recognition Accuracy**
- **Risk**: Apple Speech may not be accurate enough
- **Mitigation**: Text input is primary; voice is optional
- **Impact**: Low - text always works
- **Likelihood**: Medium

**4. Hermes Installation Path**
- **Risk**: Hermes may be installed in different locations
- **Mitigation**: Dynamic path lookup with fallbacks
- **Impact**: Low - already handled with HermesLocator
- **Likelihood**: Low

### Architectural Tradeoffs

**1. CLI vs WebSocket**
- **Choice**: CLI for MVP and long-term
- **Tradeoff**: No streaming, but simpler and more stable
- **Alternative**: WebSocket (more features, more complexity, requires dashboard)

**2. Carbon vs Modern APIs**
- **Choice**: Carbon for global hotkeys
- **Tradeoff**: Deprecated but only reliable option
- **Alternative**: Accessibility APIs (more complex, requires permission)

**3. Apple Speech vs Local Whisper**
- **Choice**: Apple Speech (if voice implemented)
- **Tradeoff**: Less accurate but built-in, no dependencies
- **Alternative**: Local Whisper (better accuracy, more resources)

**4. SwiftUI vs AppKit**
- **Choice**: SwiftUI with AppKit where necessary
- **Tradeoff**: Modern but some AppKit features needed
- **Alternative**: Pure AppKit (more control, more code)

**5. NSPanel vs NSWindow**
- **Choice**: NSPanel for floating window
- **Tradeoff**: Better for overlay but less familiar
- **Alternative**: NSWindow (more common, more control)

---

## 23. Future Expansion

### v0.2 Enhancements

**Better Voice:**
- Push-to-talk (hold hotkey)
- Voice interruption (barge-in)
- Multiple language support

**Streaming:**
- Real-time response display (if Hermes CLI adds streaming support)
- Tool activity visualization (if Hermes CLI adds tool events)
- Progress indicators

**Process Management:**
- Auto-reconnect
- Start Hermes if not running
- Background monitoring

**Approval UI:**
- Native macOS approval prompts
- Hermes integration
- User control

**Conversation:**
- Conversation history
- Resume sessions
- Multiple sessions

### v0.3 Enhancements

**Project Awareness:**
- Detect current project
- Project-specific context
- Git integration

**Development Workflows:**
- Test execution
- Build automation
- Code review

**macOS Integration:**
- Finder integration
- Spotlight integration
- Shortcuts integration

### Future Vision

**Wake Word:**
- "Hey Roger" activation
- Always listening mode

**Additional Clients:**
- iOS app
- Web app
- Android app

---

## 24. Roger v0.1 Definition of Done

### Functional Requirements

**Core Flow:**
1. Press ⌥ Space anywhere on Mac
2. Roger overlay appears
3. Type a request
4. Press Return
5. Roger shows "Processing..."
6. Roger displays Hermes response
7. Press Escape to dismiss

**Examples:**
- "Open VS Code."
- "Check my Sentinel project."
- "Search the web for today's robotics news."
- "Run the backend."
- "Check Git status."
- "Create a file."

**The actual capabilities come from Hermes. Roger's job is to make accessing those capabilities effortless.**

### Technical Requirements

- [ ] Global hotkey works in all apps
- [ ] Floating window appears/dismisses correctly
- [ ] Text input submits to Hermes
- [ ] Response displays correctly
- [ ] Error handling works
- [ ] No crashes in normal use
- [ ] Menu bar icon visible
- [ ] Escape dismisses window

### Non-Functional Requirements

- Hotkey should feel immediate
- Overlay should appear smoothly
- UI should remain responsive
- Roger should have low idle resource usage
- No blocking main-thread work

### What's NOT Required for v0.1

- Voice input (optional)
- Voice output (not required)
- Streaming (CLI integration)
- Tool activity visualization
- Approval UI
- Conversation history
- Multiple sessions
- Process management

---

## 25. OPUS IMPLEMENTATION BRIEF — V3

### Product

Build Roger, a native macOS interface/channel for Hermes.

### Stack

- Swift
- SwiftUI for UI content
- AppKit where necessary (NSPanel, NSStatusBar)
- Carbon API for global hotkeys
- Apple Speech Framework for voice (optional)

### Development

- VS Code + OpenCode + Claude Opus 4.6
- Xcode for native build/debug/signing/profiling

### Architecture

Roger is a thin client around Hermes.

**Core Principle**: Roger is the UI/UX layer. Hermes is the intelligence layer. Roger does not duplicate Hermes functionality.

### Hermes Integration

**Architecture**: Hermes CLI

**Why CLI is the correct long-term architecture:**
1. Designed for standalone applications that interface with Hermes
2. No dashboard dependency required
3. Simple process-based communication
4. Supports session continuity with `--resume`
5. Quiet mode designed for programmatic use
6. Stable and well-documented interface
7. Works independently of the gateway

**What Opus must verify before implementing:**
1. Locate Hermes executable (use `~/.local/bin/hermes` or PATH lookup)
2. Test `hermes chat -q "test" --quiet` works
3. Understand actual response format
4. Test session resume with `--resume`
5. Do NOT invent endpoints, schemas, or protocols

### First End-to-End Goal

```
Global Hotkey
   ↓
Roger Overlay
   ↓
Text Input
   ↓
Hermes (via CLI)
   ↓
Response
   ↓
Roger
```

### Critical Architecture Rules

**1. Roger is a thin interface/channel.**
Hermes owns:
- Agent reasoning
- Memory
- Tools
- Skills
- Sessions
- Model selection
- Authorization
- Execution

**2. Roger does not select or hard-code the runtime model.**
Model selection remains Hermes' responsibility.

**3. Roger does not bypass Hermes security/approval mechanisms.**
Roger should respect Hermes' security policy and display approval prompts when supported.

**4. Do not invent Hermes endpoints, schemas, event formats, authentication, or plugin APIs.**
Use only verified implementation details:
- CLI command: `hermes chat -q "query" --quiet --resume session_id`
- Response: stdout text output
- Session: `--resume` flag with session ID

### Critical Implementation Rules

1. **Locate Hermes dynamically**: Use `~/.local/bin/hermes` as primary, then PATH lookup, then common paths
2. **Handle CLI failures gracefully**: CLI may fail or block if commands require approval
3. **Session continuity**: Use `--resume` to preserve session state across requests
4. **Source tagging**: Use `--source roger` to tag Roger sessions
5. **No dashboard dependency**: Roger must work without `hermes dashboard` running

### What to Build First

1. **M0**: Test script to verify Hermes CLI
2. **M1**: Basic app shell (menu bar + floating window)
3. **M2**: Global hotkey (⌥ Space)
4. **M3**: Hermes connector (CLI integration)
5. **M4**: Text input flow (hotkey → type → Hermes → response)

### What to Avoid

1. Do NOT build custom AI/agent logic
2. Do NOT duplicate Hermes functionality
3. Do NOT over-engineer for future features
4. Do NOT ignore error handling
5. Do NOT skip accessibility
6. Do NOT hardcode credentials
7. Do NOT block main thread
8. Do NOT ignore performance
9. Do NOT build WebSocket until CLI works
10. Do NOT build voice until text works

### Resources

- Hermes CLI: `hermes chat --help`
- Carbon API: Apple Developer Documentation
- SwiftUI: Apple Developer Documentation
- NSPanel: AppKit Documentation

### Questions to Resolve During Implementation

1. Exact CLI response format
2. Error behavior of CLI
3. Timeout behavior
4. How to handle long-running requests

### Success Criteria

Roger v0.1 is successful when:

I can press ⌥ Space, type "What is 2 + 2?", press Return, and see Roger display "4" from Hermes.

Everything else is enhancement.

---

**End of Architecture & Planning Document v3**

This document provides a verified, implementation-ready blueprint for Roger v0.1. The next engineer (Claude Opus 4.6) should follow this architecture to build a working prototype, starting with verifying the Hermes CLI integration before building any UI.
