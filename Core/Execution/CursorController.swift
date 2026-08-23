import Foundation
import CoreGraphics
import AppKit

// MARK: - Event Poster Abstraction

public protocol CGEventPosterProtocol: Sendable {
    func postEvent(_ event: CGEvent) -> Bool
    func activeDisplayBoundsList() -> [CGRect]
}

public final class RealCGEventPoster: CGEventPosterProtocol, @unchecked Sendable {
    public init() {}

    public func postEvent(_ event: CGEvent) -> Bool {
        event.post(tap: .cghidEventTap)
        return true
    }

    public func activeDisplayBoundsList() -> [CGRect] {
        var displayCount: UInt32 = 0
        let errCount = CGGetActiveDisplayList(0, nil, &displayCount)
        guard errCount == .success, displayCount > 0 else { return [] }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        let errList = CGGetActiveDisplayList(displayCount, &displays, &displayCount)
        guard errList == .success else { return [] }

        return displays.map { CGDisplayBounds($0) }
    }
}

// MARK: - Cursor Controller Protocol

public protocol CursorControllerProtocol: Sendable {
    func movePointer(to point: CGPoint) async -> Bool
    func click(at point: CGPoint) async -> Bool
    func doubleClick(at point: CGPoint) async -> Bool
    func rightClick(at point: CGPoint) async -> Bool
}

// MARK: - Cursor Controller Implementation

public final class CursorController: CursorControllerProtocol, @unchecked Sendable {
    private let poster: CGEventPosterProtocol

    public init(poster: CGEventPosterProtocol = RealCGEventPoster()) {
        self.poster = poster
    }

    public func movePointer(to point: CGPoint) async -> Bool {
        guard validateCoordinate(point) else { return false }

        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            return false
        }

        return poster.postEvent(event)
    }

    public func click(at point: CGPoint) async -> Bool {
        guard validateCoordinate(point) else { return false }

        guard let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ), let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            return false
        }

        down.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventClickState, value: 1)

        let postDown = poster.postEvent(down)
        let postUp = poster.postEvent(up)
        return postDown && postUp
    }

    public func doubleClick(at point: CGPoint) async -> Bool {
        guard validateCoordinate(point) else { return false }

        guard let down1 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up1 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left),
              let down2 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up2 = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return false
        }

        down1.setIntegerValueField(.mouseEventClickState, value: 1)
        up1.setIntegerValueField(.mouseEventClickState, value: 1)
        down2.setIntegerValueField(.mouseEventClickState, value: 2)
        up2.setIntegerValueField(.mouseEventClickState, value: 2)

        let res1 = poster.postEvent(down1) && poster.postEvent(up1)
        let res2 = poster.postEvent(down2) && poster.postEvent(up2)
        return res1 && res2
    }

    public func rightClick(at point: CGPoint) async -> Bool {
        guard validateCoordinate(point) else { return false }

        guard let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .rightMouseDown,
            mouseCursorPosition: point,
            mouseButton: .right
        ), let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .rightMouseUp,
            mouseCursorPosition: point,
            mouseButton: .right
        ) else {
            return false
        }

        down.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventClickState, value: 1)

        return poster.postEvent(down) && poster.postEvent(up)
    }

    // MARK: - Validation

    public func validateCoordinate(_ point: CGPoint) -> Bool {
        guard !point.x.isNaN, !point.y.isNaN, !point.x.isInfinite, !point.y.isInfinite else {
            return false
        }

        let displays = poster.activeDisplayBoundsList()
        guard !displays.isEmpty else {
            return false
        }

        return displays.contains(where: { $0.contains(point) })
    }
}
