# Roger

A native macOS interface for Hermes Agent.

## What is Roger?

Roger is a lightweight native macOS application that gives you instant access to your existing Hermes Agent. Press a global hotkey (⌥ Space), type a request, and Roger sends it to Hermes for processing.

Roger is NOT an AI agent. Roger is NOT a replacement for Hermes. Roger is the native macOS interface/channel through which you access Hermes.

## Features

- **Global Hotkey**: Press ⌥ Space anywhere on macOS to summon Roger
- **Floating Overlay**: Compact, non-intrusive interface
- **Text Input**: Type your request and get a response from Hermes
- **Session Continuity**: Resume conversations with Hermes
- **Menu Bar**: Lives quietly in your menu bar
- **Native macOS**: Built with SwiftUI and AppKit for a native experience

## Requirements

- macOS 13.0 or later
- Hermes Agent installed (https://github.com/nousresearch/hermes-agent)

## Installation

### Option 1: Build from Source

1. Clone this repository
2. Run `./setup.sh` to set up the Xcode project
3. Open `Roger.xcodeproj` in Xcode
4. Build and run (Cmd+R)

### Option 2: Manual Setup

1. Open Xcode
2. Create a new project: macOS > App
3. Product Name: Roger
4. Interface: SwiftUI
5. Language: Swift
6. Add all Swift files from the repository
7. Set deployment target to macOS 13.0
8. Build and run

## Usage

### Global Hotkey

- Press **⌥ Space** anywhere on macOS to show/hide the Roger panel

### Menu Bar

- Click the Roger icon in the menu bar to access options
- Select "Open Roger" to show the panel
- Select "Check Hermes Status" to verify Hermes is available

### Text Input

1. Press ⌥ Space to show the Roger panel
2. Type your request in the text field
3. Press Return to submit
4. Wait for Hermes to process
5. View the response
6. Press Escape to dismiss

### Session Continuity

Roger automatically resumes conversations with Hermes. Each request maintains context from previous requests in the same session.

## Architecture

### Core Components

- **HermesTransport**: Protocol for communicating with Hermes
- **HermesCLITransport**: CLI-based transport implementation
- **HermesService**: High-level service for managing Hermes interactions
- **AppState**: Application state management
- **HotkeyManager**: Global hotkey registration
- **PanelManager**: NSPanel management

### Hermes Integration

Roger uses the Hermes CLI for communication:

```bash
hermes chat -q "Your request" --quiet --source roger
```

The CLI provides:
- Session management with `--resume`
- Quiet mode for programmatic use
- Source tagging with `--source roger`

### Transport Abstraction

The architecture uses a transport abstraction to allow future implementation of different communication methods:

```swift
protocol HermesTransport {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse
    func checkAvailability() async -> Bool
}
```

Currently implemented:
- `HermesCLITransport`: Uses Hermes CLI

Future possibilities:
- `HermesGatewayTransport`: WebSocket-based communication
- `HermesPlatformAdapter`: Platform adapter integration

## Development

### Project Structure

```
Roger/
├── App/
│   ├── AppDelegate.swift
│   └── RogerApp.swift
├── Core/
│   └── AppState.swift
├── Hermes/
│   ├── HermesTransport.swift
│   ├── HermesCLITransport.swift
│   ├── HermesService.swift
│   └── HermesLocator.swift
├── Hotkey/
│   └── HotkeyManager.swift
├── UI/
│   ├── PanelManager.swift
│   └── Views/
│       ├── PanelContentView.swift
│       └── MenuBarView.swift
├── Resources/
│   └── Info.plist
├── Tests/
└── README.md
```

### Building

1. Open `Roger.xcodeproj` in Xcode
2. Select the Roger scheme
3. Press Cmd+R to build and run

### Testing

1. Verify Hermes is available: Menu bar > Check Hermes Status
2. Test global hotkey: Press ⌥ Space
3. Test text input: Type a request and press Return
4. Test session continuity: Submit multiple requests

## Troubleshooting

### Hermes Not Available

- Ensure Hermes is installed: `hermes --version`
- Check installation path: `which hermes`
- Set custom path in UserDefaults if needed

### Global Hotkey Not Working

- Check if ⌥ Space conflicts with other shortcuts
- Verify Roger has accessibility permissions (if required)
- Try restarting the app

### Panel Not Appearing

- Click the Roger icon in the menu bar
- Select "Open Roger"
- Check if the panel is hidden behind other windows

## License

This project is for personal use.

## Acknowledgments

- Hermes Agent for the AI capabilities
- Apple for SwiftUI and AppKit frameworks
- The macOS developer community
