# Roger — Native macOS Desktop Interface for Hermes Agent

[![Swift 5.9](https://img.shields.io/badge/Swift-5.9+-FA7343?style=flat-square&logo=swift)](https://swift.org)
[![macOS 13+](https://img.shields.io/badge/macOS-13.0+_Ventura+-000000?style=flat-square&logo=apple)](https://www.apple.com/macos/)
[![Hermes Agent](https://img.shields.io/badge/Hermes_Agent-Native_Channel-FF4500?style=flat-square)](https://github.com/nousresearch/hermes-agent)

> **Roger** is a native macOS application providing desktop access to Hermes Agent via global hotkey invocation (`⌥ Space`), native accessibility tree interaction, floating panel HUDs, and background system automation.

---

## 🏗️ System Architecture

```
   ┌──────────────────────────────────────────────────────────┐
   │         Global Hotkey Daemon (⌥ Space) & Menu Bar        │
   └────────────────────────────┬─────────────────────────────┘
                                │ Hotkey Invocation Event
                                ▼
   ┌──────────────────────────────────────────────────────────┐
   │             SwiftUI / AppKit Overlay Panel HUD           │
   │  - Non-Intrusive Floating Window                          │
   │  - Conversation Response Renderer                        │
   └────────────────────────────┬─────────────────────────────┘
                                │ Query Payload & Session Context
                                ▼
   ┌──────────────────────────────────────────────────────────┐
   │            AXUIElement Accessibility Bridge              │
   │  - macOS Accessibility Tree Inspection & Control          │
   │  - Native Clipboard & Keyboard Automation                │
   └────────────────────────────┬─────────────────────────────┘
                                │ Subprocess Transport Interface
                                ▼
   ┌────────────────────────────┴─────────────────────────────┘
   │            Hermes Agent Core System Engine               │
   │  - Tool Execution & Memory Persistence                   │
   │  - CLI IPC Channel (`hermes chat --source roger`)        │
   └──────────────────────────────────────────────────────────┘
```

---

## ✨ Core Features

* **Instant Global Access (`⌥ Space`)**: Summon the floating overlay from any space or full-screen app.
* **Native AXUIElement Automation**: Directly inspects and interacts with macOS UI accessibility trees without requiring web browser wrappers.
* **Session Continuity**: Manages session state and context persistence with Hermes Agent across commands.
* **Non-Intrusive HUD & Menu Bar**: Runs silently in the macOS menu bar with zero CPU idle footprint.

---

## 🛠️ Tech Stack

* **Language**: Swift 5.9
* **Frameworks**: SwiftUI, AppKit, Carbon (Hotkey Manager), Accessibility (AXUIElement)
* **Agent IPC**: Hermes Transport Protocol over Subprocess CLI

---

## 🚀 Building & Running

### Requirements
* macOS 13.0 (Ventura) or later
* Xcode 15.0+
* Hermes Agent CLI installed

### Setup

```bash
git clone https://github.com/Vedant2330/Roger.git
cd Roger
./setup.sh
open Roger.xcodeproj
```

Press `Cmd + R` in Xcode to build and launch Roger locally.

---

## 📄 License

Private Repository © [Vedant Bodekar](https://github.com/Vedant2330)
