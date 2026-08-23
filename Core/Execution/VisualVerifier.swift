import Foundation
import CoreGraphics
import AppKit
import Vision
import ScreenCaptureKit

// MARK: - Verification Data Models

public enum VerificationStatus: String, Codable, Sendable, Equatable {
    case passed
    case failed
    case unverified
    case ambiguous
    case unsupported
}

public struct UIStateExpectation: Equatable, Sendable, Codable {
    public let expectedTitle: String?
    public let expectedRole: String?
    public let expectedSelected: Bool?
    public let expectedFocused: Bool?
    public let expectedTextToAppear: String?
    public let expectedTextToDisappear: String?
    public let targetBounds: CGRect?

    public init(
        expectedTitle: String? = nil,
        expectedRole: String? = nil,
        expectedSelected: Bool? = nil,
        expectedFocused: Bool? = nil,
        expectedTextToAppear: String? = nil,
        expectedTextToDisappear: String? = nil,
        targetBounds: CGRect? = nil
    ) {
        self.expectedTitle = expectedTitle
        self.expectedRole = expectedRole
        self.expectedSelected = expectedSelected
        self.expectedFocused = expectedFocused
        self.expectedTextToAppear = expectedTextToAppear
        self.expectedTextToDisappear = expectedTextToDisappear
        self.targetBounds = targetBounds
    }

    public static func infer(from request: VisualActionRequest, candidate: TargetCandidate?) -> UIStateExpectation {
        let label = request.targetLabel ?? request.targetDescription
        switch request.actionType {
        case .click, .doubleClick, .rightClick:
            return UIStateExpectation(
                expectedTitle: label,
                expectedRole: request.targetRole ?? candidate?.role,
                expectedSelected: true,
                expectedTextToAppear: label,
                targetBounds: candidate?.bounds
            )
        case .type:
            return UIStateExpectation(
                expectedFocused: true,
                expectedTextToAppear: request.textInput,
                targetBounds: candidate?.bounds
            )
        case .keyPress:
            return UIStateExpectation(
                expectedTextToAppear: nil
            )
        }
    }
}

public struct VerificationResult: Equatable, Sendable {
    public let status: VerificationStatus
    public let detail: String
    public let verifiedCandidate: TargetCandidate?

    public init(
        status: VerificationStatus,
        detail: String,
        verifiedCandidate: TargetCandidate? = nil
    ) {
        self.status = status
        self.detail = detail
        self.verifiedCandidate = verifiedCandidate
    }
}

// MARK: - Visual Verifier Protocol

public protocol VisualVerifierProtocol: Sendable {
    func verifyAction(
        request: VisualActionRequest,
        candidate: TargetCandidate?,
        mechanism: InteractionMechanism,
        expectation: UIStateExpectation,
        preActionOCR: [VisionRecognizedText]?
    ) async -> VerificationResult

    func verifyAction(
        request: VisualActionRequest,
        targetResolution: TargetResolution?,
        expectation: UIStateExpectation,
        preSnapshot: VisualPerceptionSnapshot?,
        postSnapshot: VisualPerceptionSnapshot?
    ) async -> VerificationResult
}

public extension VisualVerifierProtocol {
    func verifyAction(
        request: VisualActionRequest,
        targetResolution: TargetResolution?,
        expectation: UIStateExpectation,
        preSnapshot: VisualPerceptionSnapshot?,
        postSnapshot: VisualPerceptionSnapshot?
    ) async -> VerificationResult {
        return await verifyAction(
            request: request,
            candidate: targetResolution?.target?.candidate,
            mechanism: targetResolution?.availableMechanisms.first ?? .accessibility,
            expectation: expectation,
            preActionOCR: preSnapshot?.recognizedText
        )
    }
}

// MARK: - Real Visual Verifier Implementation

public final class VisualVerifier: VisualVerifierProtocol, @unchecked Sendable {
    private let accessibilityProvider: AccessibilityProviderProtocol
    private let visionProvider: VisionProviderProtocol
    private let displayBoundsProvider: @Sendable () -> CGRect
    private let settleDelayNanoseconds: UInt64
    private let maxPollingAttempts: Int

    public init(
        accessibilityProvider: AccessibilityProviderProtocol = AccessibilityProvider(),
        visionProvider: VisionProviderProtocol = RealVisionProvider(),
        displayBoundsProvider: @escaping @Sendable () -> CGRect = {
            #if os(macOS)
            return NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
            #else
            return CGRect(x: 0, y: 0, width: 1920, height: 1080)
            #endif
        },
        settleDelaySeconds: Double = 0.15,
        maxPollingAttempts: Int = 3
    ) {
        self.accessibilityProvider = accessibilityProvider
        self.visionProvider = visionProvider
        self.displayBoundsProvider = displayBoundsProvider
        self.settleDelayNanoseconds = UInt64(settleDelaySeconds * 1_000_000_000)
        self.maxPollingAttempts = maxPollingAttempts
    }

    public func verifyAction(
        request: VisualActionRequest,
        candidate: TargetCandidate?,
        mechanism: InteractionMechanism,
        expectation: UIStateExpectation,
        preActionOCR: [VisionRecognizedText]?
    ) async -> VerificationResult {
        // Settle delay to allow macOS UI rendering / animations to complete
        if settleDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: settleDelayNanoseconds)
        }

        let label = request.targetLabel ?? request.targetDescription

        // Polling loop up to maxPollingAttempts
        for attempt in 0..<maxPollingAttempts {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }

            // Level 1: Targeted Accessibility Verification
            if accessibilityProvider.isPermissionGranted() {
                let currentCandidates = await accessibilityProvider.findTargets(
                    label: label,
                    role: request.targetRole,
                    appBundleID: request.appBundleID,
                    maxDepth: 10
                )

                if let currentCandidate = currentCandidates.first {
                    var axVerified = false

                    // 1. Direct Selection/Focus State Mutation (Target element changed state from pre to post)
                    if let candidateBefore = candidate {
                        if (!candidateBefore.selected && currentCandidate.selected) || (!candidateBefore.focused && currentCandidate.focused) {
                            axVerified = true
                        }
                    } else if currentCandidate.selected || currentCandidate.focused {
                        axVerified = true
                    }

                    if axVerified {
                        return VerificationResult(
                            status: .passed,
                            detail: "Target '\(label)' state verified via Accessibility selection/focus mutation",
                            verifiedCandidate: currentCandidate
                        )
                    }
                }

                // Check frontmost window title or header (require title to match target label AND be non-empty)
                let appTargets = await accessibilityProvider.findTargets(
                    label: label,
                    role: "AXWindow",
                    appBundleID: request.appBundleID,
                    maxDepth: 5
                )
                if let win = appTargets.first, !win.title.isEmpty, win.title.lowercased().contains(label.lowercased()) && (candidate == nil || win.title.lowercased() != candidate?.title.lowercased()) {
                    return VerificationResult(
                        status: .passed,
                        detail: "Window title changed to '\(win.title)'",
                        verifiedCandidate: win
                    )
                }
            }

            // Level 2: Vision OCR Delta Verification
            do {
                let postActionOCR = try await visionProvider.captureAndRecognizeText()
                if !postActionOCR.isEmpty {
                    let cleanLabel = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

                    let preOCR = preActionOCR ?? []
                    let wasInPre = preOCR.contains(where: { item in
                        item.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).contains(cleanLabel)
                    })

                    // 1. Newly appeared OCR text (Destination UI state change)
                    let newOCRItems = postActionOCR.filter { postItem in
                        let postText = postItem.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                        return !preOCR.contains(where: { preItem in
                            preItem.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == postText
                        })
                    }

                    if !newOCRItems.isEmpty, let firstNew = newOCRItems.first {
                        let verifiedCandidate = TargetCandidate(
                            role: "AXButton",
                            title: firstNew.text,
                            bounds: CGRect(origin: .zero, size: .zero),
                            confidence: firstNew.confidence
                        )
                        return VerificationResult(
                            status: .passed,
                            detail: "New destination text '\(firstNew.text)' appeared on screen",
                            verifiedCandidate: verifiedCandidate
                        )
                    }

                    // 2. Explicitly specified expected text that was NOT in pre-action state
                    if let textToAppear = expectation.expectedTextToAppear?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
                       !textToAppear.isEmpty, textToAppear != cleanLabel {
                        let textInPre = preOCR.contains(where: { $0.text.lowercased().contains(textToAppear) })
                        let textInPost = postActionOCR.contains(where: { $0.text.lowercased().contains(textToAppear) })
                        if textInPost && !textInPre {
                            return VerificationResult(
                                status: .passed,
                                detail: "Expected text '\(expectation.expectedTextToAppear!)' verified on screen",
                                verifiedCandidate: candidate
                            )
                        }
                    }

                    // 3. Target label appeared post-action ONLY IF it was not already in pre-action state
                    let match = postActionOCR.first(where: { item in
                        let text = item.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                        return text == cleanLabel || text.contains(cleanLabel)
                    })

                    if let matchItem = match, !wasInPre {
                        let verifiedCandidate = TargetCandidate(
                            role: "AXButton",
                            title: matchItem.text,
                            bounds: CGRect(origin: .zero, size: .zero),
                            confidence: matchItem.confidence
                        )
                        return VerificationResult(
                            status: .passed,
                            detail: "Target '\(label)' newly visible in Vision OCR",
                            verifiedCandidate: verifiedCandidate
                        )
                    }
                }
            } catch {
                // OCR error ignored
            }
        }

        return VerificationResult(
            status: .unverified,
            detail: "Could not verify that action on '\(label)' modified UI state",
            verifiedCandidate: candidate
        )
    }

    public func verifyAction(
        request: VisualActionRequest,
        targetResolution: TargetResolution?,
        expectation: UIStateExpectation,
        preSnapshot: VisualPerceptionSnapshot?,
        postSnapshot: VisualPerceptionSnapshot?
    ) async -> VerificationResult {
        if settleDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: settleDelayNanoseconds)
        }

        let label = request.targetLabel ?? request.targetDescription
        let cleanLabel = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Accessibility State & Selection / Focus / Value Mutation Verification
        if let post = postSnapshot {
            let preTargets = preSnapshot?.accessibilityTargets ?? []
            let postTargets = post.accessibilityTargets

            let preTarget = preTargets.first(where: { $0.label.lowercased().contains(cleanLabel) })
            let postTarget = postTargets.first(where: { $0.label.lowercased().contains(cleanLabel) })

            if let postT = postTarget {
                // Selection or Focus mutation (must change from pre to post, or post is selected/focused when pre was not)
                if let preT = preTarget {
                    if (!preT.selected && postT.selected) || (!preT.focused && postT.focused) {
                        return VerificationResult(
                            status: .passed,
                            detail: "Target '\(label)' selection/focus changed from false to true",
                            verifiedCandidate: postT.candidate
                        )
                    }
                } else if postT.selected || postT.focused {
                    return VerificationResult(
                        status: .passed,
                        detail: "Target '\(label)' selection/focus mutation verified",
                        verifiedCandidate: postT.candidate
                    )
                }

                if let preCand = preTarget?.candidate, let postCand = postT.candidate,
                   preCand.value != postCand.value && postCand.value != nil {
                    return VerificationResult(
                        status: .passed,
                        detail: "Target '\(label)' value changed",
                        verifiedCandidate: postCand
                    )
                }
            }

            // Check if target disappeared post action (e.g. dialog closed or item removed)
            if preTarget != nil && postTarget == nil && expectation.expectedTextToDisappear != nil {
                return VerificationResult(
                    status: .passed,
                    detail: "Target '\(label)' disappeared after action",
                    verifiedCandidate: nil
                )
            }

            // Window title / application context change (require app name or window title to actually change or be a newly matched window)
            let preApp = preSnapshot?.frontmostApplication
            if let frontApp = post.frontmostApplication, let appName = frontApp.localizedName, appName.lowercased().contains(cleanLabel), preApp?.localizedName != appName {
                return VerificationResult(
                    status: .passed,
                    detail: "Frontmost application changed to '\(appName)'",
                    verifiedCandidate: postTarget?.candidate
                )
            }

            // Window title / application context change (require title to actually change or be a newly matched window)
            let preWindows = preSnapshot?.windows ?? []
            for win in post.windows {
                if let title = win.title, title.lowercased().contains(cleanLabel) {
                    let wasInPreWindow = preWindows.contains(where: { preW in preW.title == win.title })
                    if !wasInPreWindow {
                        return VerificationResult(
                            status: .passed,
                            detail: "Window title changed to '\(title)'",
                            verifiedCandidate: postTarget?.candidate
                        )
                    }
                }
            }

            // Vision OCR delta verification
            let preOCR = preSnapshot?.recognizedText ?? []
            let postOCR = post.recognizedText

            if !postOCR.isEmpty {
                // Destination OCR appeared (e.g. "About", "Software Update", "Storage" when General clicked)
                let newOCRItems = postOCR.filter { postItem in
                    let postText = postItem.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                    return !preOCR.contains(where: { preItem in
                        preItem.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == postText
                    })
                }

                if !newOCRItems.isEmpty, let firstNew = newOCRItems.first {
                    let cand = TargetCandidate(role: "AXButton", title: firstNew.text, bounds: .zero, confidence: firstNew.confidence)
                    return VerificationResult(
                        status: .passed,
                        detail: "New destination text '\(firstNew.text)' appeared on screen",
                        verifiedCandidate: cand
                    )
                }

                if let expectedAppear = expectation.expectedTextToAppear?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
                   !expectedAppear.isEmpty, expectedAppear != cleanLabel {
                    let textInPre = preOCR.contains(where: { $0.text.lowercased().contains(expectedAppear) })
                    let textInPost = postOCR.contains(where: { $0.text.lowercased().contains(expectedAppear) })
                    if textInPost && !textInPre {
                        return VerificationResult(
                            status: .passed,
                            detail: "Expected text '\(expectation.expectedTextToAppear!)' verified on screen",
                            verifiedCandidate: postTarget?.candidate
                        )
                    }
                }
            }
        }

        // Fallback to primary candidate verification path
        let candidateToVerify = targetResolution?.target?.candidate
        let mech = targetResolution?.availableMechanisms.first ?? .accessibility
        return await verifyAction(
            request: request,
            candidate: candidateToVerify,
            mechanism: mech,
            expectation: expectation,
            preActionOCR: preSnapshot?.recognizedText
        )
    }
}
