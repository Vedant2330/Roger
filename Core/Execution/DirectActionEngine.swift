import Foundation
import AppKit

/// Category of direct deterministic macOS actions that do not require heavyweight agentic planning.
public enum DirectActionKind: String, Codable, Sendable {
    case launchApplication
    case openURL
    case setVolumeLevel
    case lockScreen
    case captureScreen
}

/// Result returned from direct macOS action execution.
public struct DirectActionResult: Equatable, Sendable {
    public let success: Bool
    public let resultText: String
    public let kind: DirectActionKind

    public init(success: Bool, resultText: String, kind: DirectActionKind) {
        self.success = success
        self.resultText = resultText
        self.kind = kind
    }
}

/// Engine for executing deterministic macOS direct actions without agentic overhead.
public struct DirectActionEngine: Sendable {
    public init() {}

    /// Executes a deterministic macOS direct action safely.
    public static func execute(kind: DirectActionKind, target: String = "", arguments: [String: String] = [:]) async -> DirectActionResult {
        switch kind {
        case .launchApplication:
            let appName = target.isEmpty ? (arguments["name"] ?? arguments["appName"] ?? "Safari") : target
            let success = launchApp(named: appName)
            let text = success ? "Opened \(appName)" : "Couldn't open \(appName)"
            return DirectActionResult(success: success, resultText: text, kind: kind)

        case .openURL:
            let urlString = target.isEmpty ? (arguments["url"] ?? "https://apple.com") : target
            let success = openWebURL(urlString)
            let text = success ? "Opened \(urlString)" : "Couldn't open \(urlString)"
            return DirectActionResult(success: success, resultText: text, kind: kind)

        case .setVolumeLevel:
            let levelStr = arguments["level"] ?? target
            let level = Int(levelStr) ?? 50
            let success = setVolume(level: level)
            let text = success ? "Set volume to \(level) percent" : "Couldn't set volume"
            return DirectActionResult(success: success, resultText: text, kind: kind)

        case .lockScreen:
            let success = lockScreenDisplay()
            let text = success ? "Locked your screen" : "Couldn't lock screen"
            return DirectActionResult(success: success, resultText: text, kind: kind)

        case .captureScreen:
            let success = captureScreenshot()
            let text = success ? "Saved screenshot to your Desktop" : "Couldn't capture screenshot"
            return DirectActionResult(success: success, resultText: text, kind: kind)
        }
    }

    private static func launchApp(named name: String) -> Bool {
        let workspace = NSWorkspace.shared
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let appURL = workspace.urlForApplication(withBundleIdentifier: cleanName) ?? workspace.fullPath(forApplication: cleanName).map({ URL(fileURLWithPath: $0) }) {
            let config = NSWorkspace.OpenConfiguration()
            workspace.openApplication(at: appURL, configuration: config, completionHandler: nil)
            return true
        }
        // Fallback to open -a command
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["-a", cleanName]
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func openWebURL(_ urlString: String) -> Bool {
        var str = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !str.hasPrefix("http://") && !str.hasPrefix("https://") {
            str = "https://" + str
        }
        if let url = URL(string: str) {
            return NSWorkspace.shared.open(url)
        }
        return false
    }

    private static func setVolume(level: Int) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "set volume output volume \(level)"]
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func lockScreenDisplay() -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["displaysleepnow"]
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func captureScreenshot() -> Bool {
        let desktopURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/Screenshot_\(Int(Date().timeIntervalSince1970)).png")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = [desktopURL.path]
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}
