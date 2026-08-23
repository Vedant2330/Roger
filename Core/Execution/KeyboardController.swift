import Foundation
import CoreGraphics

// MARK: - Keyboard Event Poster Abstraction

public protocol KeyboardEventPosterProtocol: Sendable {
    func postEvent(_ event: CGEvent) -> Bool
}

public final class RealKeyboardEventPoster: KeyboardEventPosterProtocol, @unchecked Sendable {
    public init() {}

    public func postEvent(_ event: CGEvent) -> Bool {
        event.post(tap: .cghidEventTap)
        return true
    }
}

// MARK: - Keyboard Controller Protocol

public protocol KeyboardControllerProtocol: Sendable {
    func typeText(_ text: String) async -> Bool
    func postShortcut(keyCode: CGKeyCode, flags: CGEventFlags) async -> Bool
}

// MARK: - Keyboard Controller Implementation

public final class KeyboardController: KeyboardControllerProtocol, @unchecked Sendable {
    private let poster: KeyboardEventPosterProtocol

    public init(poster: KeyboardEventPosterProtocol = RealKeyboardEventPoster()) {
        self.poster = poster
    }

    public func typeText(_ text: String) async -> Bool {
        if text.isEmpty {
            return true
        }

        var allSuccess = true
        for char in text.utf16 {
            var codeUnit = char
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else {
                return false
            }

            down.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)
            up.keyboardSetUnicodeString(stringLength: 1, unicodeString: &codeUnit)

            let p1 = poster.postEvent(down)
            let p2 = poster.postEvent(up)
            if !p1 || !p2 {
                allSuccess = false
            }
        }
        return allSuccess
    }

    public func postShortcut(keyCode: CGKeyCode, flags: CGEventFlags) async -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            return false
        }

        down.flags = flags
        up.flags = flags

        let p1 = poster.postEvent(down)
        let p2 = poster.postEvent(up)
        return p1 && p2
    }
}
