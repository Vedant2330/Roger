import Foundation
import CoreGraphics

/// Value-type abstraction representing a UI target candidate discovered via Accessibility or Visual OCR.
/// Does NOT expose raw C pointers or AXUIElement references across module boundaries.
public struct TargetCandidate: Equatable, Sendable, Identifiable, Codable {
    public let id: UUID
    public let role: String
    public let title: String
    public let value: String?
    public let descriptionText: String?
    public let identifier: String?
    public let bounds: CGRect
    public let confidence: Float
    public let appBundleID: String?
    public let pid: pid_t?
    public let enabled: Bool
    public let focused: Bool
    public let selected: Bool

    /// Convenience accessor for element description.
    public var description: String? {
        descriptionText
    }

    public init(
        id: UUID = UUID(),
        role: String,
        title: String,
        value: String? = nil,
        descriptionText: String? = nil,
        identifier: String? = nil,
        bounds: CGRect,
        confidence: Float = 1.0,
        appBundleID: String? = nil,
        pid: pid_t? = nil,
        enabled: Bool = true,
        focused: Bool = false,
        selected: Bool = false
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.value = value
        self.descriptionText = descriptionText
        self.identifier = identifier
        self.bounds = bounds
        self.confidence = confidence
        self.appBundleID = appBundleID
        self.pid = pid
        self.enabled = enabled
        self.focused = focused
        self.selected = selected
    }

    /// Calculated center point of the target's bounding box.
    public var center: CGPoint {
        CGPoint(x: bounds.midX, y: bounds.midY)
    }
}
