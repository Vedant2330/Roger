import Foundation
import CoreGraphics
import AppKit
import Vision
import ScreenCaptureKit

// MARK: - Application & Window Context

public struct ApplicationContext: Sendable, Equatable, Codable {
    public let bundleIdentifier: String?
    public let processIdentifier: pid_t
    public let localizedName: String?

    public init(bundleIdentifier: String? = nil, processIdentifier: pid_t, localizedName: String? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.processIdentifier = processIdentifier
        self.localizedName = localizedName
    }
}

public struct WindowContext: Sendable, Equatable, Codable {
    public let windowID: CGWindowID
    public let title: String?
    public let bounds: CGRect
    public let isMain: Bool

    public init(windowID: CGWindowID, title: String? = nil, bounds: CGRect, isMain: Bool = false) {
        self.windowID = windowID
        self.title = title
        self.bounds = bounds
        self.isMain = isMain
    }
}

// MARK: - Perception Source & Perceived Element

public enum PerceptionSource: String, Codable, Sendable, Equatable {
    case accessibility
    case visionOCR
    case combined
}

public struct PerceivedUIElement: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let label: String
    public let role: String?
    public let bounds: CGRect
    public let selected: Bool
    public let focused: Bool
    public let enabled: Bool
    public let confidence: Double
    public let source: PerceptionSource
    public let candidate: TargetCandidate?

    public init(
        id: UUID = UUID(),
        label: String,
        role: String? = nil,
        bounds: CGRect,
        selected: Bool = false,
        focused: Bool = false,
        enabled: Bool = true,
        confidence: Double = 1.0,
        source: PerceptionSource = .accessibility,
        candidate: TargetCandidate? = nil
    ) {
        self.id = id
        self.label = label
        self.role = role
        self.bounds = bounds
        self.selected = selected
        self.focused = focused
        self.enabled = enabled
        self.confidence = confidence
        self.source = source
        self.candidate = candidate
    }

    public var center: CGPoint {
        CGPoint(x: bounds.midX, y: bounds.midY)
    }
}

// MARK: - Perception Snapshot

public struct VisualPerceptionSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let frontmostApplication: ApplicationContext?
    public let windows: [WindowContext]
    public let accessibilityTargets: [PerceivedUIElement]
    public let recognizedText: [VisionRecognizedText]
    public let screenBounds: CGRect

    public init(
        timestamp: Date = Date(),
        frontmostApplication: ApplicationContext? = nil,
        windows: [WindowContext] = [],
        accessibilityTargets: [PerceivedUIElement] = [],
        recognizedText: [VisionRecognizedText] = [],
        screenBounds: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    ) {
        self.timestamp = timestamp
        self.frontmostApplication = frontmostApplication
        self.windows = windows
        self.accessibilityTargets = accessibilityTargets
        self.recognizedText = recognizedText
        self.screenBounds = screenBounds
    }
}

// MARK: - Spatial Region & Search Query Abstractions

public enum SpatialRegion: String, Sendable, Equatable, Codable {
    case topRight
    case topLeft
    case bottomRight
    case bottomLeft
    case top
    case bottom
    case left
    case right

    public func matches(point: CGPoint, bounds: CGRect) -> Bool {
        let midX = bounds.midX
        let midY = bounds.midY
        switch self {
        case .topRight:
            return point.x >= midX && point.y <= midY
        case .topLeft:
            return point.x < midX && point.y <= midY
        case .bottomRight:
            return point.x >= midX && point.y > midY
        case .bottomLeft:
            return point.x < midX && point.y > midY
        case .top:
            return point.y <= midY
        case .bottom:
            return point.y > midY
        case .left:
            return point.x < midX
        case .right:
            return point.x >= midX
        }
    }
}

public struct TargetSearchQuery: Sendable, Equatable {
    public let rawSearch: String
    public let cleanLabel: String
    public let spatialRegion: SpatialRegion?
    public let contextualTerm: String?

    public static func parse(from raw: String) -> TargetSearchQuery {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Strip conversational filler phrases first
        var workingText = lower
        let fillerPhrases = [
            "which is on the upper right", "which is up there in the right side", "up there in the right side", "which is up there on the right", "which is up there in the right",
            "which is on the right side", "which is on the right upside", "which is on the right", "which is in the top right", "which is in the top-right", "which is",
            "up there in the right", "up there on the right", "up there in the left", "up there on the left", "up there", "click on it", "click on", "check for", "write up there", "on it"
        ]
        for filler in fillerPhrases {
            workingText = workingText.replacingOccurrences(of: filler, with: "")
        }

        var region: SpatialRegion? = nil

        if workingText.contains("right upside") || workingText.contains("right top") || workingText.contains("top right") || workingText.contains("top-right") || workingText.contains("right-top") || workingText.contains("upper right") || workingText.contains("upper-right") || lower.contains("right upside") || lower.contains("upper right") {
            region = .topRight
        } else if workingText.contains("left top") || workingText.contains("top left") || workingText.contains("top-left") || workingText.contains("left-top") || workingText.contains("upper left") || workingText.contains("upper-left") || lower.contains("upper left") {
            region = .topLeft
        } else if workingText.contains("right bottom") || workingText.contains("bottom right") || workingText.contains("bottom-right") || workingText.contains("right-bottom") || workingText.contains("lower right") || workingText.contains("lower-right") || lower.contains("lower right") {
            region = .bottomRight
        } else if workingText.contains("left bottom") || workingText.contains("bottom left") || workingText.contains("bottom-left") || workingText.contains("left-bottom") || workingText.contains("lower left") || workingText.contains("lower-left") || lower.contains("lower left") {
            region = .bottomLeft
        } else if workingText.contains("top") || workingText.contains("upper") || lower.contains("top") {
            region = .top
        } else if workingText.contains("bottom") || workingText.contains("lower") || lower.contains("bottom") {
            region = .bottom
        } else if workingText.contains("left") || lower.contains("left") {
            region = .left
        } else if workingText.contains("right") || workingText.contains("right side") || lower.contains("right side") || lower.contains("right") {
            region = .right
        }

        // 2. Strip spatial phrases
        let spatialPhrases = [
            "on the right top", "on the top right", "in the top right", "in the top-right", "on top right", "right top", "top right", "top-right", "right-top", "upper right", "upper-right", "on the upper right",
            "on the left top", "on the top left", "in the top left", "in the top-left", "on top left", "left top", "top left", "top-left", "left-top", "upper left", "upper-left", "on the upper left",
            "on the right bottom", "on the bottom right", "in the bottom right", "in the bottom-right", "on bottom right", "right bottom", "bottom right", "bottom-right", "right-bottom", "lower right", "lower-right", "on the lower right",
            "on the left bottom", "on the bottom left", "in the bottom left", "in the bottom-left", "on bottom left", "left bottom", "bottom left", "bottom-left", "left-bottom", "lower left", "lower-left", "on the lower left",
            "on the right side", "on the left side", "in the right side", "in the left side", "right upside", "on the right upside", "right side", "left side",
            "on the right", "on the left", "in the top", "at the top", "on top", "in the bottom", "at the bottom", "on bottom",
            "near the top right", "near top right", "near the top", "on right", "on left"
        ]
        for phrase in spatialPhrases {
            workingText = workingText.replacingOccurrences(of: phrase, with: "")
        }

        // 3. Context extraction (e.g. "on my YouTube tab", "of YouTube", "on YouTube", "in Chrome", "in VS Code", "on Finder")
        var context: String? = nil
        let contextPatterns = [
            #"\b(?:on|in|of|for|inside)\s+(?:my\s+)?([A-Za-z0-9_\-\s]+?)\s+(?:tab|window|app|application|page)\b"#,
            #"\b(?:on|in|of|for|inside)\s+my\s+([A-Za-z0-9_\-\s]+)\b"#,
            #"\b(?:on|in|of|for|inside)\s+([A-Za-z0-9_\-\s]+)\b"#
        ]

        let stopWords: Set<String> = [
            "the", "a", "an", "my", "top", "bottom", "left", "right", "upper", "lower",
            "screen", "button", "icon", "menu", "option", "side", "page", "tab", "window", "app", "desktop"
        ]

        var matchedContextPhrase: String? = nil
        for pattern in contextPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: workingText, options: [], range: NSRange(workingText.startIndex..., in: workingText)) {
                if let contextRange = Range(match.range(at: 1), in: workingText) {
                    let extracted = String(workingText[contextRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let lowerExtracted = extracted.lowercased()
                    if !stopWords.contains(lowerExtracted) && !extracted.isEmpty {
                        context = extracted
                        if let fullRange = Range(match.range(at: 0), in: workingText) {
                            matchedContextPhrase = String(workingText[fullRange])
                        }
                        break
                    }
                }
            }
        }

        var clean = workingText
        if let matchedContextPhrase {
            clean = clean.replacingOccurrences(of: matchedContextPhrase.lowercased(), with: "")
        }

        let noiseWords = ["button", "icon", "menu", "option", "link", "the", "a", "an", "on", "in", "at", "near", "of", "for", "click", "press", "top", "right", "left", "bottom", "my", "tab", "window", "app", "which", "is", "up", "there", "side", "upside"]
        var tokens = clean.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        tokens = tokens.filter { !noiseWords.contains($0) }

        let cleanLabel = tokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        return TargetSearchQuery(
            rawSearch: raw,
            cleanLabel: cleanLabel.isEmpty ? raw : cleanLabel,
            spatialRegion: region,
            contextualTerm: context
        )
    }
}

// MARK: - Target Resolution Contract

public struct TargetResolution: Sendable, Equatable {
    public enum AmbiguityState: Sendable, Equatable {
        case resolved
        case ambiguous(matches: [PerceivedUIElement])
        case notFound
    }

    public let target: PerceivedUIElement?
    public let displayLabel: String
    public let bounds: CGRect?
    public let confidence: Double
    public let applicationContext: ApplicationContext?
    public let availableMechanisms: [InteractionMechanism]
    public let ambiguityState: AmbiguityState

    public init(
        target: PerceivedUIElement? = nil,
        displayLabel: String,
        bounds: CGRect? = nil,
        confidence: Double = 0.0,
        applicationContext: ApplicationContext? = nil,
        availableMechanisms: [InteractionMechanism] = [],
        ambiguityState: AmbiguityState
    ) {
        self.target = target
        self.displayLabel = displayLabel
        self.bounds = bounds
        self.confidence = confidence
        self.applicationContext = applicationContext
        self.availableMechanisms = availableMechanisms
        self.ambiguityState = ambiguityState
    }
}

// MARK: - Visual Perception Engine Protocol & Implementation

public protocol VisualPerceptionProtocol: Sendable {
    func perceive(targetLabel: String?, appBundleID: String?) async throws -> VisualPerceptionSnapshot
    func resolveTarget(request: VisualActionRequest, snapshot: VisualPerceptionSnapshot) -> TargetResolution
}

public final class VisualPerceptionEngine: VisualPerceptionProtocol, @unchecked Sendable {
    private let accessibilityProvider: AccessibilityProviderProtocol
    private let visionProvider: VisionProviderProtocol
    private let displayBoundsProvider: @Sendable () -> CGRect
    private let coordinateTransformer: CoordinateTransformerProtocol

    public init(
        accessibilityProvider: AccessibilityProviderProtocol = AccessibilityProvider(),
        visionProvider: VisionProviderProtocol = RealVisionProvider(),
        coordinateTransformer: CoordinateTransformerProtocol = CoordinateTransformer(),
        displayBoundsProvider: @escaping @Sendable () -> CGRect = {
            #if os(macOS)
            return NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
            #else
            return CGRect(x: 0, y: 0, width: 1920, height: 1080)
            #endif
        }
    ) {
        self.accessibilityProvider = accessibilityProvider
        self.visionProvider = visionProvider
        self.coordinateTransformer = coordinateTransformer
        self.displayBoundsProvider = displayBoundsProvider
    }

    public func perceive(targetLabel: String? = nil, appBundleID: String? = nil) async throws -> VisualPerceptionSnapshot {
        let displayBounds = displayBoundsProvider()

        // 1. Frontmost Application context
        var frontmostApp: ApplicationContext? = nil
        #if os(macOS)
        if let app = NSWorkspace.shared.frontmostApplication {
            frontmostApp = ApplicationContext(
                bundleIdentifier: app.bundleIdentifier,
                processIdentifier: app.processIdentifier,
                localizedName: app.localizedName
            )
        }
        #endif

        // 2. Windows via ScreenCaptureKit excluding Roger PID
        var windowContexts: [WindowContext] = []
        let rogerPID = ProcessInfo.processInfo.processIdentifier

        #if os(macOS)
        do {
            let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            for window in shareable.windows {
                if let owner = window.owningApplication, owner.processID != rogerPID {
                    let frame = window.frame
                    let windowCtx = WindowContext(
                        windowID: window.windowID,
                        title: window.title,
                        bounds: frame,
                        isMain: window.isOnScreen
                    )
                    windowContexts.append(windowCtx)
                }
            }
        } catch {
            // Permission or mock environment fallback
        }
        #endif

        // 3. Accessibility Targets
        var perceivedAXTargets: [PerceivedUIElement] = []
        if accessibilityProvider.isPermissionGranted() {
            let searchLabel = targetLabel ?? ""
            let candidates = await accessibilityProvider.findTargets(
                label: searchLabel,
                role: nil,
                appBundleID: appBundleID,
                maxDepth: 10
            )
            for cand in candidates {
                let perceived = PerceivedUIElement(
                    id: cand.id,
                    label: cand.title,
                    role: cand.role,
                    bounds: cand.bounds,
                    selected: cand.selected,
                    focused: cand.focused,
                    enabled: cand.enabled,
                    confidence: Double(cand.confidence),
                    source: .accessibility,
                    candidate: cand
                )
                perceivedAXTargets.append(perceived)
            }
        }

        // 4. Vision OCR (Run when Accessibility is insufficient)
        var recognized: [VisionRecognizedText] = []
        if perceivedAXTargets.isEmpty {
            do {
                recognized = try await visionProvider.captureAndRecognizeText()
            } catch {
                // OCR fallback
            }
        }

        return VisualPerceptionSnapshot(
            timestamp: Date(),
            frontmostApplication: frontmostApp,
            windows: windowContexts,
            accessibilityTargets: perceivedAXTargets,
            recognizedText: recognized,
            screenBounds: displayBounds
        )
    }

    public func resolveTarget(request: VisualActionRequest, snapshot: VisualPerceptionSnapshot) -> TargetResolution {
        let cleanSearch = (request.targetLabel ?? request.targetDescription).trimmingCharacters(in: .whitespacesAndNewlines)
        let displayLabel = cleanSearch
        let searchLower = cleanSearch.lowercased()

        if searchLower.isEmpty {
            return TargetResolution(
                target: nil,
                displayLabel: displayLabel,
                bounds: nil,
                confidence: 0.0,
                applicationContext: snapshot.frontmostApplication,
                availableMechanisms: [],
                ambiguityState: .notFound
            )
        }

        let searchQuery = TargetSearchQuery.parse(from: cleanSearch)
        let coreLabelLower = searchQuery.cleanLabel.lowercased()
        var candidateElements: [PerceivedUIElement] = []

        // 1. Accessibility matching
        for axElem in snapshot.accessibilityTargets {
            let labelLower = axElem.label.lowercased()
            var score: Double = 0.0

            if labelLower == searchLower || labelLower == coreLabelLower {
                score = axElem.confidence
            } else if labelLower.contains(coreLabelLower) || coreLabelLower.contains(labelLower) || searchLower.contains(labelLower) {
                score = axElem.confidence * 0.9
            } else if let role = axElem.role, let reqRole = request.targetRole, role.caseInsensitiveCompare(reqRole) == .orderedSame {
                score = axElem.confidence * 0.8
            }

            if score > 0.0 {
                var finalScore = score

                // 1. Spatial evaluation
                if let region = searchQuery.spatialRegion, axElem.bounds != .zero {
                    let elemCenter = CGPoint(x: axElem.bounds.midX, y: axElem.bounds.midY)
                    if region.matches(point: elemCenter, bounds: snapshot.screenBounds) {
                        finalScore = min(1.0, finalScore * 1.1)
                    } else {
                        finalScore = finalScore * 0.2
                    }
                }

                // 2. Context evaluation
                if let contextTerm = searchQuery.contextualTerm {
                    let inContext = self.isCandidateInContext(
                        candidateBounds: axElem.bounds,
                        candidatePID: axElem.candidate?.pid,
                        candidateAppBundleID: axElem.candidate?.appBundleID,
                        contextualTerm: contextTerm,
                        snapshot: snapshot
                    )
                    if inContext {
                        finalScore = min(1.0, finalScore * 1.2)
                    } else {
                        finalScore = finalScore * 0.1
                    }
                }

                if finalScore >= 0.4 {
                    let updated = PerceivedUIElement(
                        id: axElem.id,
                        label: axElem.label,
                        role: axElem.role,
                        bounds: axElem.bounds,
                        selected: axElem.selected,
                        focused: axElem.focused,
                        enabled: axElem.enabled,
                        confidence: finalScore,
                        source: .accessibility,
                        candidate: axElem.candidate
                    )
                    candidateElements.append(updated)
                }
            }
        }

        // 2. Vision OCR matching
        let displayBounds = snapshot.screenBounds
        for ocr in snapshot.recognizedText {
            let textLower = ocr.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            var score: Double = 0.0

            if textLower == searchLower || textLower == coreLabelLower {
                score = Double(ocr.confidence)
            } else if textLower.contains(coreLabelLower) || coreLabelLower.contains(textLower) || searchLower.contains(textLower) {
                score = Double(ocr.confidence) * 0.85
            } else {
                let normText = textLower.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "button", with: "").trimmingCharacters(in: .whitespaces)
                let normSearch = coreLabelLower.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "button", with: "").trimmingCharacters(in: .whitespaces)
                if !normSearch.isEmpty && normText == normSearch {
                    score = Double(ocr.confidence) * 0.80
                }
            }

            if score > 0.0 {
                let bounds: CGRect
                if let point = coordinateTransformer.visionNormalizedRectToQuartzPoint(visionBounds: ocr.normalizedBounds, displayBounds: displayBounds) {
                    bounds = CGRect(origin: point, size: .zero)
                } else {
                    bounds = .zero
                }

                var finalScore = score

                // 1. Spatial evaluation
                if let region = searchQuery.spatialRegion, bounds != .zero {
                    let elemCenter = CGPoint(x: bounds.midX, y: bounds.midY)
                    if region.matches(point: elemCenter, bounds: displayBounds) {
                        finalScore = min(1.0, finalScore * 1.1)
                    } else {
                        finalScore = finalScore * 0.2
                    }
                }

                // 2. Context evaluation
                if let contextTerm = searchQuery.contextualTerm {
                    let inContext = self.isCandidateInContext(
                        candidateBounds: bounds,
                        candidatePID: nil,
                        candidateAppBundleID: nil,
                        contextualTerm: contextTerm,
                        snapshot: snapshot
                    )
                    if inContext {
                        finalScore = min(1.0, finalScore * 1.2)
                    } else {
                        finalScore = finalScore * 0.1
                    }
                }

                if finalScore >= 0.4 {
                    // Check if this matches an existing candidate spatially
                    if let existingIndex = candidateElements.firstIndex(where: { cand in
                        if cand.source == .accessibility {
                            let labelMatch = cand.label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == textLower
                            let boundsOverlap = cand.bounds != .zero && bounds != .zero && (cand.bounds.contains(bounds.origin) || bounds.contains(cand.bounds.origin) || cand.bounds.intersects(bounds))
                            return labelMatch || boundsOverlap
                        } else {
                            return cand.bounds != .zero && bounds != .zero && (cand.bounds.contains(bounds.origin) || bounds.contains(cand.bounds.origin) || cand.bounds.intersects(bounds))
                        }
                    }) {
                        let existing = candidateElements[existingIndex]
                        let combinedConfidence = min(1.0, max(existing.confidence, finalScore) + 0.05)
                        candidateElements[existingIndex] = PerceivedUIElement(
                            id: existing.id,
                            label: existing.label,
                            role: existing.role,
                            bounds: existing.bounds,
                            selected: existing.selected,
                            focused: existing.focused,
                            enabled: existing.enabled,
                            confidence: combinedConfidence,
                            source: .combined,
                            candidate: existing.candidate
                        )
                    } else {
                        let perceived = PerceivedUIElement(
                            label: ocr.text,
                            role: "AXButton",
                            bounds: bounds,
                            selected: false,
                            focused: false,
                            enabled: true,
                            confidence: finalScore,
                            source: .visionOCR,
                            candidate: TargetCandidate(role: "AXButton", title: ocr.text, bounds: bounds, confidence: Float(finalScore))
                        )
                        candidateElements.append(perceived)
                    }
                }
            }
        }

        if candidateElements.isEmpty {
            return TargetResolution(
                target: nil,
                displayLabel: displayLabel,
                bounds: nil,
                confidence: 0.0,
                applicationContext: snapshot.frontmostApplication,
                availableMechanisms: [],
                ambiguityState: .notFound
            )
        }

        let sorted = candidateElements.sorted(by: { $0.confidence > $1.confidence })
        let maxConfidence = sorted.first!.confidence

        let topMatches = sorted.filter { abs($0.confidence - maxConfidence) < 0.01 }

        if topMatches.count > 1 {
            return TargetResolution(
                target: nil,
                displayLabel: displayLabel,
                bounds: nil,
                confidence: maxConfidence,
                applicationContext: snapshot.frontmostApplication,
                availableMechanisms: [],
                ambiguityState: .ambiguous(matches: topMatches)
            )
        }

        let bestTarget = topMatches[0]
        let mechanisms: [InteractionMechanism]
        switch bestTarget.source {
        case .accessibility:
            mechanisms = [.accessibility, .visionCoordinate]
        case .visionOCR:
            mechanisms = [.visionCoordinate]
        case .combined:
            mechanisms = [.accessibility, .visionCoordinate]
        }

        return TargetResolution(
            target: bestTarget,
            displayLabel: displayLabel,
            bounds: bestTarget.bounds,
            confidence: bestTarget.confidence,
            applicationContext: snapshot.frontmostApplication,
            availableMechanisms: mechanisms,
            ambiguityState: .resolved
        )
    }

    private func isCandidateInContext(
        candidateBounds: CGRect,
        candidatePID: pid_t?,
        candidateAppBundleID: String?,
        contextualTerm: String,
        snapshot: VisualPerceptionSnapshot
    ) -> Bool {
        let ctxLower = contextualTerm.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ctxLower.isEmpty else { return false }

        // 1. Matching window context by title
        let matchingWindows = snapshot.windows.filter { win in
            guard let title = win.title?.lowercased(), !title.isEmpty else { return false }
            return title.contains(ctxLower)
        }

        if !matchingWindows.isEmpty {
            if candidateBounds != .zero {
                let candidateCenter = CGPoint(x: candidateBounds.midX, y: candidateBounds.midY)
                for win in matchingWindows {
                    if win.bounds.contains(candidateCenter) || win.bounds.intersects(candidateBounds) {
                        return true
                    }
                }
                return false
            } else {
                return true
            }
        }

        // 2. Matching frontmost application context
        if let frontApp = snapshot.frontmostApplication {
            if let name = frontApp.localizedName?.lowercased(), name.contains(ctxLower) {
                return true
            }
            if let bundleID = frontApp.bundleIdentifier?.lowercased(), bundleID.contains(ctxLower) {
                return true
            }
        }

        // 3. Matching candidate app bundle identifier
        if let appBundleID = candidateAppBundleID?.lowercased(), appBundleID.contains(ctxLower) {
            return true
        }

        return false
    }
}
