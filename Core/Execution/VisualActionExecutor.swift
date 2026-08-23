import Foundation
import CoreGraphics
import AppKit
import Vision
import ScreenCaptureKit

// MARK: - Visual Action Request & Result Abstractions

public enum VisualActionType: String, Codable, Sendable, Equatable {
    case click
    case doubleClick
    case rightClick
    case type
    case keyPress
}

public struct VisualActionRequest: Equatable, Sendable, Codable {
    public let actionType: VisualActionType
    public let targetDescription: String
    public let targetRole: String?
    public let targetLabel: String?
    public let appBundleID: String?
    public let coordinates: CGPoint?
    public let textInput: String?
    public let originalRequest: String

    public init(
        actionType: VisualActionType,
        targetDescription: String,
        targetRole: String? = nil,
        targetLabel: String? = nil,
        appBundleID: String? = nil,
        coordinates: CGPoint? = nil,
        textInput: String? = nil,
        originalRequest: String
    ) {
        self.actionType = actionType
        self.targetDescription = targetDescription
        self.targetRole = targetRole
        self.targetLabel = targetLabel
        self.appBundleID = appBundleID
        self.coordinates = coordinates
        self.textInput = textInput
        self.originalRequest = originalRequest
    }

    /// Natural text parser helper for VisualActionRequest.
    public static func parse(from text: String) -> VisualActionRequest {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = clean.lowercased()

        if lower.hasPrefix("double click") || lower.hasPrefix("double-click") {
            let target = parseTargetText(clean, prefixCount: 12)
            return VisualActionRequest(
                actionType: .doubleClick,
                targetDescription: target,
                targetLabel: target,
                originalRequest: clean
            )
        } else if lower.hasPrefix("right click") || lower.hasPrefix("right-click") {
            let target = parseTargetText(clean, prefixCount: 11)
            return VisualActionRequest(
                actionType: .rightClick,
                targetDescription: target,
                targetLabel: target,
                originalRequest: clean
            )
        } else if lower.hasPrefix("click") {
            let target = parseTargetText(clean, prefixCount: 5)
            let role = inferRole(from: clean)
            let label = extractTargetLabel(from: target)
            return VisualActionRequest(
                actionType: .click,
                targetDescription: target,
                targetRole: role,
                targetLabel: label,
                originalRequest: clean
            )
        } else if lower.hasPrefix("press") {
            let target = parseTargetText(clean, prefixCount: 5)
            let label = extractTargetLabel(from: target)
            return VisualActionRequest(
                actionType: .click,
                targetDescription: target,
                targetRole: "AXButton",
                targetLabel: label,
                originalRequest: clean
            )
        } else if lower.hasPrefix("type") {
            let (target, textToType) = parseTypeRequest(clean)
            return VisualActionRequest(
                actionType: .type,
                targetDescription: target,
                targetLabel: target.isEmpty ? nil : target,
                textInput: textToType,
                originalRequest: clean
            )
        } else {
            return VisualActionRequest(
                actionType: .click,
                targetDescription: clean,
                targetLabel: clean,
                originalRequest: clean
            )
        }
    }

    private static func parseTargetText(_ text: String, prefixCount: Int) -> String {
        guard text.count > prefixCount else { return text }
        var sub = String(text.dropFirst(prefixCount)).trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.lowercased().hasPrefix("on ") { sub = String(sub.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines) }
        if sub.lowercased().hasPrefix("the ") { sub = String(sub.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines) }
        if sub.lowercased().hasPrefix("in ") { sub = String(sub.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines) }
        return sub
    }

    private static func extractTargetLabel(from targetText: String) -> String {
        var clean = targetText
        let lower = clean.lowercased()
        if lower.hasSuffix(" button") {
            clean = String(clean.dropLast(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if lower.hasSuffix(" icon") {
            clean = String(clean.dropLast(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if lower.hasSuffix(" menu") {
            clean = String(clean.dropLast(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return clean
    }

    private static func inferRole(from text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("button") { return "AXButton" }
        if lower.contains("menu") { return "AXMenu" }
        if lower.contains("text field") || lower.contains("input") { return "AXTextField" }
        return nil
    }

    private static func parseTypeRequest(_ text: String) -> (target: String, textToType: String) {
        let clean = String(text.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = clean.lowercased()
        if let intoRange = lower.range(of: " into ") {
            let typeStr = String(clean[..<intoRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let targetStr = String(clean[intoRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (targetStr, typeStr)
        }
        return ("", clean)
    }
}

public enum VisualExecutionStatus: String, Codable, Sendable, Equatable {
    case success
    case failure
    case ambiguous
    case unsupported
}

public enum InteractionMechanism: String, Codable, Sendable, Equatable {
    case accessibility
    case visionCoordinate
}

public struct VisualActionResult: Equatable, Sendable {
    public let status: VisualExecutionStatus
    public let verificationStatus: VerificationStatus
    public let message: String
    public let targetCandidate: TargetCandidate?
    public let mechanism: InteractionMechanism?
    public let actionType: VisualActionType
    public let attempts: Int
    public let metrics: PhaseIIIDMetrics?

    public init(
        status: VisualExecutionStatus,
        verificationStatus: VerificationStatus = .unverified,
        message: String,
        targetCandidate: TargetCandidate? = nil,
        mechanism: InteractionMechanism? = nil,
        actionType: VisualActionType,
        attempts: Int = 1,
        metrics: PhaseIIIDMetrics? = nil
    ) {
        self.status = status
        self.verificationStatus = verificationStatus
        self.message = message
        self.targetCandidate = targetCandidate
        self.mechanism = mechanism
        self.actionType = actionType
        self.attempts = attempts
        self.metrics = metrics
    }
}

public enum ActionIdempotency: String, Sendable, Equatable {
    case safeToRetry
    case conditionallySafe
    case neverAutoRetry
}

// MARK: - Vision Provider Protocol & Real Implementation

public struct VisionRecognizedText: Equatable, Sendable {
    public let text: String
    public let normalizedBounds: CGRect
    public let confidence: Float

    public init(text: String, normalizedBounds: CGRect, confidence: Float = 1.0) {
        self.text = text
        self.normalizedBounds = normalizedBounds
        self.confidence = confidence
    }
}

public protocol VisionProviderProtocol: Sendable {
    func captureAndRecognizeText() async throws -> [VisionRecognizedText]
}

public final class RealVisionProvider: VisionProviderProtocol, @unchecked Sendable {
    public init() {}

    public func captureAndRecognizeText() async throws -> [VisionRecognizedText] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let rogerPID = ProcessInfo.processInfo.processIdentifier
        let rogerWindows = content.windows.filter { $0.owningApplication?.processID == rogerPID }

        let mainDisplayID = CGMainDisplayID()
        guard let targetDisplay = content.displays.first(where: { $0.displayID == mainDisplayID }) ?? content.displays.first else {
            throw NSError(domain: "ScreenCaptureKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "No active screen display available"])
        }

        let filter = SCContentFilter(display: targetDisplay, excludingWindows: rogerWindows)
        let config = SCStreamConfiguration()
        config.width = targetDisplay.width
        config.height = targetDisplay.height
        config.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                guard let observations = request.results as? [VNRecognizedTextObservation], error == nil else {
                    continuation.resume(returning: [])
                    return
                }
                let items = observations.compactMap { obs -> VisionRecognizedText? in
                    guard let top = obs.topCandidates(1).first else { return nil }
                    return VisionRecognizedText(
                        text: top.string,
                        normalizedBounds: obs.boundingBox,
                        confidence: top.confidence
                    )
                }
                continuation.resume(returning: items)
            }
            request.recognitionLevel = .accurate
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }
}

// MARK: - Visual Action Executor Protocol & Implementation

public protocol VisualActionExecutorProtocol: Sendable {
    func execute(request: VisualActionRequest) async -> VisualActionResult
}

public final class VisualActionExecutor: VisualActionExecutorProtocol, @unchecked Sendable {
    private let accessibilityProvider: AccessibilityProviderProtocol
    private let visionProvider: VisionProviderProtocol
    private let verifier: VisualVerifierProtocol
    private let coordinateTransformer: CoordinateTransformerProtocol
    private let cursorController: CursorControllerProtocol
    private let keyboardController: KeyboardControllerProtocol
    private let perceptionEngine: VisualPerceptionProtocol
    private let displayBoundsProvider: @Sendable () -> CGRect

    public init(
        accessibilityProvider: AccessibilityProviderProtocol = AccessibilityProvider(),
        visionProvider: VisionProviderProtocol = RealVisionProvider(),
        verifier: VisualVerifierProtocol? = nil,
        coordinateTransformer: CoordinateTransformerProtocol = CoordinateTransformer(),
        cursorController: CursorControllerProtocol = CursorController(),
        keyboardController: KeyboardControllerProtocol = KeyboardController(),
        perceptionEngine: VisualPerceptionProtocol? = nil,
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
        self.verifier = verifier ?? VisualVerifier(
            accessibilityProvider: accessibilityProvider,
            visionProvider: visionProvider,
            displayBoundsProvider: displayBoundsProvider
        )
        self.coordinateTransformer = coordinateTransformer
        self.cursorController = cursorController
        self.keyboardController = keyboardController
        self.perceptionEngine = perceptionEngine ?? VisualPerceptionEngine(
            accessibilityProvider: accessibilityProvider,
            visionProvider: visionProvider,
            coordinateTransformer: coordinateTransformer,
            displayBoundsProvider: displayBoundsProvider
        )
        self.displayBoundsProvider = displayBoundsProvider
    }

    public static func classifyIdempotency(request: VisualActionRequest) -> ActionIdempotency {
        let label = (request.targetLabel ?? request.targetDescription).lowercased()

        if label.contains("delete") || label.contains("remove") || label.contains("format") ||
           label.contains("send") || label.contains("purchase") || label.contains("reset") {
            return .neverAutoRetry
        }

        switch request.actionType {
        case .click:
            if label.contains("toggle") || label.contains("switch") || label.contains("increment") || label.contains("decrement") {
                return .neverAutoRetry
            }
            return .safeToRetry
        case .doubleClick:
            return .conditionallySafe
        case .rightClick:
            return .safeToRetry
        case .type:
            return .neverAutoRetry
        case .keyPress:
            return .neverAutoRetry
        }
    }

    public func execute(request: VisualActionRequest) async -> VisualActionResult {
        // Step 1: ActionPolicy authorization check BEFORE physical interaction
        let context = PolicyContext(userPrompt: request.originalRequest)
        let policyDecision = ActionPolicy.evaluateGoal(request.originalRequest, context: context)
        switch policyDecision {
        case .deny:
            return VisualActionResult(
                status: .failure,
                verificationStatus: .failed,
                message: "Action denied by security policy.",
                actionType: request.actionType
            )
        case .confirm(_, let prompt):
            return VisualActionResult(
                status: .ambiguous,
                verificationStatus: .ambiguous,
                message: prompt,
                actionType: request.actionType
            )
        case .allow:
            break
        }

        let targetLabel = request.targetLabel ?? request.targetDescription

        // Step 2: Pre-Action Perception
        let preStart = Date()
        let preSnapshot = (try? await perceptionEngine.perceive(targetLabel: targetLabel, appBundleID: request.appBundleID)) ?? VisualPerceptionSnapshot()
        let preLatency = Date().timeIntervalSince(preStart)

        // Step 3: Target Resolution
        let resStart = Date()
        let resolution = perceptionEngine.resolveTarget(request: request, snapshot: preSnapshot)
        let resLatency = Date().timeIntervalSince(resStart)

        // Ambiguous check
        if case .ambiguous = resolution.ambiguityState {
            let mech = resolution.availableMechanisms.first ?? .accessibility
            return VisualActionResult(
                status: .ambiguous,
                verificationStatus: .ambiguous,
                message: "Found multiple matching targets for '\(targetLabel)'",
                mechanism: mech,
                actionType: request.actionType,
                metrics: PhaseIIIDMetrics(prePerceptionLatency: preLatency, targetResolutionLatency: resLatency)
            )
        }

        // Not Found check
        if resolution.ambiguityState == .notFound || resolution.target == nil {
            if request.actionType == .keyPress {
                let keyText = request.targetLabel ?? request.targetDescription
                if !keyText.isEmpty {
                    let ok = await keyboardController.typeText(keyText)
                    if ok {
                        return VisualActionResult(
                            status: .success,
                            verificationStatus: .passed,
                            message: "Pressed key '\(keyText)'",
                            targetCandidate: nil,
                            mechanism: .accessibility,
                            actionType: .keyPress,
                            metrics: PhaseIIIDMetrics(prePerceptionLatency: preLatency, targetResolutionLatency: resLatency)
                        )
                    }
                }
            } else if request.actionType == .type && targetLabel.isEmpty {
                let textToType = request.textInput ?? ""
                let ok = await keyboardController.typeText(textToType)
                if ok {
                    return VisualActionResult(
                        status: .success,
                        verificationStatus: .passed,
                        message: "Typed '\(textToType)'",
                        targetCandidate: nil,
                        mechanism: .accessibility,
                        actionType: .type,
                        metrics: PhaseIIIDMetrics(prePerceptionLatency: preLatency, targetResolutionLatency: resLatency)
                    )
                }
            }

            return VisualActionResult(
                status: .failure,
                verificationStatus: .failed,
                message: "Could not find target '\(targetLabel)'",
                actionType: request.actionType,
                metrics: PhaseIIIDMetrics(prePerceptionLatency: preLatency, targetResolutionLatency: resLatency)
            )
        }

        guard let targetElement = resolution.target else {
            return VisualActionResult(
                status: .failure,
                verificationStatus: .failed,
                message: "Could not find target '\(targetLabel)'",
                actionType: request.actionType,
                metrics: PhaseIIIDMetrics(prePerceptionLatency: preLatency, targetResolutionLatency: resLatency)
            )
        }

        let candidate = targetElement.candidate ?? TargetCandidate(
            role: targetElement.role ?? "AXButton",
            title: targetElement.label,
            bounds: targetElement.bounds,
            confidence: Float(targetElement.confidence),
            enabled: targetElement.enabled,
            focused: targetElement.focused,
            selected: targetElement.selected
        )

        let mechanism: InteractionMechanism = targetElement.source == .visionOCR ? .visionCoordinate : .accessibility

        return await executeAndVerifyWithClosedLoop(
            request: request,
            resolution: resolution,
            candidate: candidate,
            mechanism: mechanism,
            preSnapshot: preSnapshot,
            preLatency: preLatency,
            resLatency: resLatency
        )
    }

    private func executeAndVerifyWithClosedLoop(
        request: VisualActionRequest,
        resolution: TargetResolution,
        candidate: TargetCandidate,
        mechanism: InteractionMechanism,
        preSnapshot: VisualPerceptionSnapshot,
        preLatency: Double,
        resLatency: Double
    ) async -> VisualActionResult {
        let idempotency = VisualActionExecutor.classifyIdempotency(request: request)
        let expectation = UIStateExpectation.infer(from: request, candidate: candidate)
        let displayLabel = (request.targetLabel ?? request.targetDescription).trimmingCharacters(in: .whitespacesAndNewlines)
        let successDisplayLabel = displayLabel.isEmpty ? candidate.title : displayLabel

        // Attempt 1: Execute primary action
        let actionStart = Date()
        var actionExecuted = false
        var usedAXPress = false

        switch request.actionType {
        case .click:
            if mechanism == .accessibility && accessibilityProvider.isPermissionGranted() {
                let pressOk = await accessibilityProvider.performPress(candidate: candidate)
                if pressOk {
                    actionExecuted = true
                    usedAXPress = true
                } else if candidate.bounds != .zero {
                    actionExecuted = await cursorController.click(at: candidate.center)
                }
            } else if candidate.bounds != .zero {
                actionExecuted = await cursorController.click(at: candidate.center)
            }
        case .doubleClick:
            if candidate.bounds != .zero {
                actionExecuted = await cursorController.doubleClick(at: candidate.center)
            }
        case .rightClick:
            if candidate.bounds != .zero {
                actionExecuted = await cursorController.rightClick(at: candidate.center)
            }
        case .type:
            if candidate.bounds != .zero {
                _ = await cursorController.click(at: candidate.center)
            }
            actionExecuted = await keyboardController.typeText(request.textInput ?? "")
        case .keyPress:
            actionExecuted = await keyboardController.typeText(request.targetLabel ?? request.targetDescription)
        }

        let actionLatency = Date().timeIntervalSince(actionStart)

        guard actionExecuted else {
            return VisualActionResult(
                status: .failure,
                verificationStatus: .failed,
                message: "Failed to perform physical action on '\(candidate.title)'",
                targetCandidate: candidate,
                mechanism: mechanism,
                actionType: request.actionType,
                attempts: 1,
                metrics: PhaseIIIDMetrics(prePerceptionLatency: preLatency, targetResolutionLatency: resLatency, actionLatency: actionLatency)
            )
        }

        // Post-Action Perception 1
        let postStart = Date()
        let postSnapshot = (try? await perceptionEngine.perceive(targetLabel: request.targetLabel ?? request.targetDescription, appBundleID: request.appBundleID)) ?? VisualPerceptionSnapshot()
        let postLatency = Date().timeIntervalSince(postStart)

        // Verification Attempt 1
        let verifyStart = Date()
        let vResult1 = await verifier.verifyAction(
            request: request,
            targetResolution: resolution,
            expectation: expectation,
            preSnapshot: preSnapshot,
            postSnapshot: postSnapshot
        )
        let verifyLatency = Date().timeIntervalSince(verifyStart)

        let metrics1 = PhaseIIIDMetrics(
            prePerceptionLatency: preLatency,
            targetResolutionLatency: resLatency,
            actionLatency: actionLatency,
            postPerceptionLatency: postLatency,
            verificationLatency: verifyLatency,
            retryCount: 0
        )

        if vResult1.status == .passed {
            return VisualActionResult(
                status: .success,
                verificationStatus: .passed,
                message: "Clicked '\(successDisplayLabel)'",
                targetCandidate: vResult1.verifiedCandidate ?? candidate,
                mechanism: mechanism,
                actionType: request.actionType,
                attempts: 1,
                metrics: metrics1
            )
        }

        // Attempt 2: Closed-Loop Safe Retry with NEW Perception & NEW Target Bounds
        let canRetry = (idempotency == .safeToRetry || idempotency == .conditionallySafe)

        // Sub-Attempt 1.5: If AXPress returned success but failed verification (common on web controls e.g. Chrome), fall back to physical mouse click BEFORE full re-perception ONLY IF no re-perception retry is possible
        if usedAXPress && candidate.bounds != .zero && (vResult1.status == .failed || vResult1.status == .unverified) && !canRetry {
            let cursorClickOk = await cursorController.click(at: candidate.center)
            if cursorClickOk {
                let fallbackPostSnapshot = (try? await perceptionEngine.perceive(targetLabel: request.targetLabel ?? request.targetDescription, appBundleID: request.appBundleID)) ?? VisualPerceptionSnapshot()
                let vResultFallback = await verifier.verifyAction(
                    request: request,
                    targetResolution: resolution,
                    expectation: expectation,
                    preSnapshot: preSnapshot,
                    postSnapshot: fallbackPostSnapshot
                )
                if vResultFallback.status == .passed {
                    return VisualActionResult(
                        status: .success,
                        verificationStatus: .passed,
                        message: "Clicked '\(successDisplayLabel)'",
                        targetCandidate: vResultFallback.verifiedCandidate ?? candidate,
                        mechanism: .visionCoordinate,
                        actionType: request.actionType,
                        attempts: 2,
                        metrics: metrics1
                    )
                }
            }
        }

        if canRetry {
            let retryContext = PolicyContext(userPrompt: request.originalRequest)
            let policyCheck = ActionPolicy.evaluateGoal(request.originalRequest, context: retryContext)
            guard case .allow = policyCheck else {
                return VisualActionResult(
                    status: .failure,
                    verificationStatus: vResult1.status,
                    message: "I attempted to \(request.originalRequest), sir, but I couldn't verify that the section opened.",
                    targetCandidate: candidate,
                    mechanism: mechanism,
                    actionType: request.actionType,
                    attempts: 1,
                    metrics: metrics1
                )
            }

            // NEW PERCEPTION!
            let retryPreStart = Date()
            let newPreSnapshot = (try? await perceptionEngine.perceive(targetLabel: request.targetLabel ?? request.targetDescription, appBundleID: request.appBundleID)) ?? VisualPerceptionSnapshot()
            let retryPreLatency = Date().timeIntervalSince(retryPreStart)

            // NEW TARGET RESOLUTION!
            let retryResStart = Date()
            let newResolution = perceptionEngine.resolveTarget(request: request, snapshot: newPreSnapshot)
            let retryResLatency = Date().timeIntervalSince(retryResStart)

            if case .resolved = newResolution.ambiguityState, let newTarget = newResolution.target {
                let newCandidate = newTarget.candidate ?? TargetCandidate(
                    role: newTarget.role ?? "AXButton",
                    title: newTarget.label,
                    bounds: newTarget.bounds,
                    confidence: Float(newTarget.confidence)
                )

                let retryActionStart = Date()
                var retryExecuted = false
                if newTarget.bounds != .zero {
                    retryExecuted = await cursorController.click(at: newTarget.center)
                } else if usedAXPress {
                    retryExecuted = await cursorController.click(at: candidate.center)
                }
                let retryActionLatency = Date().timeIntervalSince(retryActionStart)

                if retryExecuted {
                    // NEW POST-ACTION PERCEPTION!
                    let retryPostStart = Date()
                    let newPostSnapshot = (try? await perceptionEngine.perceive(targetLabel: request.targetLabel ?? request.targetDescription, appBundleID: request.appBundleID)) ?? VisualPerceptionSnapshot()
                    let retryPostLatency = Date().timeIntervalSince(retryPostStart)

                    let retryVerifyStart = Date()
                    let vResult2 = await verifier.verifyAction(
                        request: request,
                        targetResolution: newResolution,
                        expectation: expectation,
                        preSnapshot: newPreSnapshot,
                        postSnapshot: newPostSnapshot
                    )
                    let retryVerifyLatency = Date().timeIntervalSince(retryVerifyStart)

                    let retryMetrics = PhaseIIIDMetrics(
                        prePerceptionLatency: retryPreLatency,
                        targetResolutionLatency: retryResLatency,
                        actionLatency: retryActionLatency,
                        postPerceptionLatency: retryPostLatency,
                        verificationLatency: retryVerifyLatency,
                        retryCount: 1
                    )

                    if vResult2.status == .passed {
                        return VisualActionResult(
                            status: .success,
                            verificationStatus: .passed,
                            message: "Clicked '\(successDisplayLabel)'",
                            targetCandidate: vResult2.verifiedCandidate ?? newCandidate,
                            mechanism: mechanism,
                            actionType: request.actionType,
                            attempts: 2,
                            metrics: retryMetrics
                        )
                    }
                }
            }
        }

        let attemptsCount = canRetry ? 2 : 1
        return VisualActionResult(
            status: .failure,
            verificationStatus: vResult1.status,
            message: "I attempted to \(request.originalRequest), sir, but I couldn't verify that the section opened.",
            targetCandidate: candidate,
            mechanism: mechanism,
            actionType: request.actionType,
            attempts: attemptsCount,
            metrics: metrics1
        )
    }

    // MARK: - Execution & Verification Helpers

    private func executeAndVerifyPrimitiveAction(
        request: VisualActionRequest,
        candidate: TargetCandidate,
        mechanism: InteractionMechanism
    ) async -> VisualActionResult {
        let idempotency = VisualActionExecutor.classifyIdempotency(request: request)
        let expectation = UIStateExpectation.infer(from: request, candidate: candidate)
        let preOCR = try? await visionProvider.captureAndRecognizeText()

        // Attempt 1: Execute primary action
        var actionExecuted = false
        var usedAXPress = false

        switch request.actionType {
        case .click:
            let pressOk = await accessibilityProvider.performPress(candidate: candidate)
            if pressOk {
                actionExecuted = true
                usedAXPress = true
            } else if candidate.bounds != .zero {
                let cursorOk = await cursorController.click(at: candidate.center)
                if cursorOk {
                    actionExecuted = true
                }
            }
        case .doubleClick:
            if candidate.bounds != .zero {
                actionExecuted = await cursorController.doubleClick(at: candidate.center)
            }
        case .rightClick:
            if candidate.bounds != .zero {
                actionExecuted = await cursorController.rightClick(at: candidate.center)
            }
        case .type:
            if candidate.bounds != .zero {
                _ = await cursorController.click(at: candidate.center)
            }
            actionExecuted = await keyboardController.typeText(request.textInput ?? "")
        case .keyPress:
            actionExecuted = await keyboardController.typeText(request.targetLabel ?? request.targetDescription)
        }

        guard actionExecuted else {
            return VisualActionResult(
                status: .failure,
                verificationStatus: .failed,
                message: "Failed to perform physical action on '\(candidate.title)'",
                targetCandidate: candidate,
                mechanism: mechanism,
                actionType: request.actionType,
                attempts: 1
            )
        }

        // Post-Action Verification for Attempt 1
        let vResult1 = await verifier.verifyAction(
            request: request,
            candidate: candidate,
            mechanism: mechanism,
            expectation: expectation,
            preActionOCR: preOCR
        )

        let displayLabel = (request.targetLabel ?? request.targetDescription).trimmingCharacters(in: .whitespacesAndNewlines)
        let successDisplayLabel = displayLabel.isEmpty ? candidate.title : displayLabel

        if vResult1.status == .passed {
            return VisualActionResult(
                status: .success,
                verificationStatus: .passed,
                message: "Clicked '\(successDisplayLabel)'",
                targetCandidate: vResult1.verifiedCandidate ?? candidate,
                mechanism: mechanism,
                actionType: request.actionType,
                attempts: 1
            )
        }

        // Attempt 2: Physical Cursor Click Fallback if Attempt 1 was unverified & safe to retry
        if (idempotency == .safeToRetry || idempotency == .conditionallySafe) && usedAXPress && candidate.bounds != .zero {
            let cursorClickOk = await cursorController.click(at: candidate.center)
            if cursorClickOk {
                let vResult2 = await verifier.verifyAction(
                    request: request,
                    candidate: candidate,
                    mechanism: mechanism,
                    expectation: expectation,
                    preActionOCR: preOCR
                )
                if vResult2.status == .passed {
                    return VisualActionResult(
                        status: .success,
                        verificationStatus: .passed,
                        message: "Clicked '\(successDisplayLabel)'",
                        targetCandidate: vResult2.verifiedCandidate ?? candidate,
                        mechanism: mechanism,
                        actionType: request.actionType,
                        attempts: 2
                    )
                }
            }
        }

        // False-success prevention: return failure / unverified status if state mutation wasn't confirmed
        let attemptsCount = (idempotency == .safeToRetry && usedAXPress) ? 2 : 1
        return VisualActionResult(
            status: .failure,
            verificationStatus: vResult1.status,
            message: "I attempted to \(request.originalRequest), sir, but I couldn't verify that the section opened.",
            targetCandidate: candidate,
            mechanism: mechanism,
            actionType: request.actionType,
            attempts: attemptsCount
        )
    }

    private func executePhysicalActionAtPoint(
        request: VisualActionRequest,
        point: CGPoint,
        candidate: TargetCandidate,
        mechanism: InteractionMechanism
    ) async -> VisualActionResult {
        let idempotency = VisualActionExecutor.classifyIdempotency(request: request)
        let expectation = UIStateExpectation.infer(from: request, candidate: candidate)
        let preOCR = try? await visionProvider.captureAndRecognizeText()

        var actionExecuted = false
        switch request.actionType {
        case .click:
            actionExecuted = await cursorController.click(at: point)
        case .doubleClick:
            actionExecuted = await cursorController.doubleClick(at: point)
        case .rightClick:
            actionExecuted = await cursorController.rightClick(at: point)
        case .type:
            _ = await cursorController.click(at: point)
            actionExecuted = await keyboardController.typeText(request.textInput ?? "")
        case .keyPress:
            actionExecuted = await keyboardController.typeText(request.targetDescription)
        }

        guard actionExecuted else {
            return VisualActionResult(
                status: .failure,
                verificationStatus: .failed,
                message: "Failed to click at coordinate",
                targetCandidate: candidate,
                mechanism: mechanism,
                actionType: request.actionType,
                attempts: 1
            )
        }

        let vResult = await verifier.verifyAction(
            request: request,
            candidate: candidate,
            mechanism: mechanism,
            expectation: expectation,
            preActionOCR: preOCR
        )

        if vResult.status == .passed {
            return VisualActionResult(
                status: .success,
                verificationStatus: .passed,
                message: "Clicked '\(candidate.title)'",
                targetCandidate: candidate,
                mechanism: mechanism,
                actionType: request.actionType,
                attempts: 1
            )
        }

        // Retry if idempotent
        if idempotency == .safeToRetry {
            let retryClickOk = await cursorController.click(at: point)
            if retryClickOk {
                let vResult2 = await verifier.verifyAction(
                    request: request,
                    candidate: candidate,
                    mechanism: mechanism,
                    expectation: expectation,
                    preActionOCR: preOCR
                )
                if vResult2.status == .passed {
                    return VisualActionResult(
                        status: .success,
                        verificationStatus: .passed,
                        message: "Clicked '\(candidate.title)'",
                        targetCandidate: candidate,
                        mechanism: mechanism,
                        actionType: request.actionType,
                        attempts: 2
                    )
                }
            }
        }

        return VisualActionResult(
            status: .failure,
            verificationStatus: vResult.status,
            message: "I attempted to \(request.originalRequest), sir, but I couldn't verify that the target responded.",
            targetCandidate: candidate,
            mechanism: mechanism,
            actionType: request.actionType,
            attempts: idempotency == .safeToRetry ? 2 : 1
        )
    }

    // MARK: - OCR Matching Helpers

    private struct OCRMatch {
        let item: VisionRecognizedText
        let score: Float
    }

    private func matchOCRItems(items: [VisionRecognizedText], searchLabel: String) -> [OCRMatch] {
        let cleanSearch = searchLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanSearch.isEmpty else { return [] }

        var results: [OCRMatch] = []
        for item in items {
            let itemText = item.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            var score: Float = 0.0
            if itemText == cleanSearch {
                score = 1.0
            } else if itemText.contains(cleanSearch) {
                score = 0.9
            } else {
                let normalizedItem = itemText.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "button", with: "").trimmingCharacters(in: .whitespaces)
                let normalizedSearch = cleanSearch.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "button", with: "").trimmingCharacters(in: .whitespaces)
                if !normalizedSearch.isEmpty && normalizedItem == normalizedSearch {
                    score = 0.85
                }
            }

            if score > 0.0 {
                results.append(OCRMatch(item: item, score: score * item.confidence))
            }
        }

        return results.sorted(by: { $0.score > $1.score })
    }

    private func selectTopOCRMatches(_ matches: [OCRMatch]) -> [OCRMatch] {
        guard let topScore = matches.first?.score else { return [] }
        return matches.filter { abs($0.score - topScore) < 0.001 }
    }
}
