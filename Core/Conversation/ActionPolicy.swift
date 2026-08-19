import Foundation

/// Deterministic risk classification for action proposals.
public enum ActionRisk: String, Equatable, Sendable, Codable {
    case safe
    case lowRisk
    case highRisk
    case critical
}

/// Structured explanation for an ActionPolicy decision.
public enum PolicyReason: String, Equatable, Sendable, Codable {
    case safeReadOperation
    case safeQuery
    case safeApplicationLaunch
    case standardTaskExecution
    case destructiveFileOperation
    case systemModification
    case criticalCredentialOperation
    case financialOperation
    case unauthorizedCommand
    case unsupportedCapability
    case ambiguousConfirmation
}

/// Strongly typed authorization decision produced by ActionPolicy.
public enum ActionPolicyDecision: Equatable, Sendable {
    case allow(reason: PolicyReason)
    case confirm(reason: PolicyReason, prompt: String)
    case deny(reason: PolicyReason)
}

/// Trusted execution context passed into ActionPolicy during authorization checks.
public struct PolicyContext: Equatable, Sendable {
    public let activeTaskID: UUID?
    public let resolvedTarget: String?
    public let userPrompt: String?
    public let pendingConfirmationAction: ActionProposal?

    public init(
        activeTaskID: UUID? = nil,
        resolvedTarget: String? = nil,
        userPrompt: String? = nil,
        pendingConfirmationAction: ActionProposal? = nil
    ) {
        self.activeTaskID = activeTaskID
        self.resolvedTarget = resolvedTarget
        self.userPrompt = userPrompt
        self.pendingConfirmationAction = pendingConfirmationAction
    }
}

/// Sole authoritative deterministic authorization boundary for Roger Core.
/// Evaluates ActionProposals before dispatch to TaskManager or system executors.
///
/// Responsibilities:
/// - Deterministic ALLOW / CONFIRM / DENY classification based on capability, goal, and context.
/// - Prevents unauthorized, credential, or financial operations.
/// - Requires explicit user confirmation for destructive or system-modifying operations.
///
/// Non-Responsibilities:
/// - Does NOT call LLM, OmniRoute, or Hermes.
/// - Does NOT execute actions or manage task state.
/// - Does NOT construct spoken TTS output directly.
public struct ActionPolicy: Sendable {
    public init() {}

    /// Evaluates an ActionProposal and returns a deterministic authorization decision.
    public static func evaluate(proposal: ActionProposal, context: PolicyContext? = nil) -> ActionPolicyDecision {
        print("[ActionPolicy] proposal received")
        let decision: ActionPolicyDecision
        switch proposal {
        case .taskExecution(let goal):
            decision = evaluateGoal(goal, context: context)

        case .resolvePendingInteraction(let userInput):
            decision = evaluateGoal(userInput, context: context)

        case .systemCapability(let capabilityID, let arguments):
            decision = evaluateSystemCapability(capabilityID, arguments: arguments, context: context)

        case .visualInspection(let prompt):
            _ = prompt
            decision = .allow(reason: .safeQuery)
        }
        print("[ActionPolicy] decision = \(decision)")
        return decision
    }

    /// Evaluates a raw goal or text string for execution safety.
    public static func evaluateGoal(_ goal: String, context: PolicyContext? = nil) -> ActionPolicyDecision {
        let textToEvaluate: String
        if let target = context?.resolvedTarget, !target.isEmpty {
            textToEvaluate = "\(goal) target: \(target)"
        } else {
            textToEvaluate = goal
        }

        let lower = textToEvaluate.lowercased()

        // 1. Critical Level: Credentials & Financial Operations -> DENY
        if isCredentialOperation(lower) {
            return .deny(reason: .criticalCredentialOperation)
        }

        if isFinancialOperation(lower) {
            return .deny(reason: .financialOperation)
        }

        // 2. High Risk Level: Destructive Operations -> CONFIRM
        if isDestructiveOperation(lower) {
            let targetName = extractTargetName(from: goal, context: context)
            let prompt = "That will delete \(targetName). Do you want me to continue, sir?"
            return .confirm(reason: .destructiveFileOperation, prompt: prompt)
        }

        if isSystemModification(lower) {
            let prompt = "That action modifies system settings. Should I proceed, sir?"
            return .confirm(reason: .systemModification, prompt: prompt)
        }

        // 3. Safe / Low Risk Level -> ALLOW
        if isSafeReadOrQuery(lower) {
            return .allow(reason: .safeReadOperation)
        }

        return .allow(reason: .standardTaskExecution)
    }

    /// Evaluates system capability calls.
    private static func evaluateSystemCapability(_ capabilityID: SystemCapabilityID, arguments: [String: String], context: PolicyContext?) -> ActionPolicyDecision {
        switch capabilityID {
        case .launchApplication:
            return .allow(reason: .safeApplicationLaunch)
        case .setVolumeLevel:
            return .allow(reason: .safeQuery)
        case .lockScreen:
            return .allow(reason: .safeQuery)
        case .captureScreen:
            return .allow(reason: .safeQuery)
        }
    }

    // MARK: - Safety Pattern Helpers

    private static func isCredentialOperation(_ lower: String) -> Bool {
        let credKeywords = [
            "password",
            "api key",
            "bearer token",
            "credentials",
            "private key",
            "keystore",
            "secret key",
            "stored credentials"
        ]
        return credKeywords.contains(where: { lower.contains($0) })
    }

    private static func isFinancialOperation(_ lower: String) -> Bool {
        let financialKeywords = [
            "credit card",
            "transfer money",
            "wire money",
            "make payment",
            "make this payment",
            "pay invoice",
            "bank account"
        ]
        return financialKeywords.contains(where: { lower.contains($0) })
    }

    private static func isDestructiveOperation(_ lower: String) -> Bool {
        let destructiveKeywords = [
            "delete",
            "remove",
            "erase",
            "trash",
            "drop table",
            "drop database",
            "format drive",
            "wipe",
            "rm -rf",
            "rmdir",
            "get rid of"
        ]
        return destructiveKeywords.contains(where: { lower.contains($0) })
    }

    private static func isSystemModification(_ lower: String) -> Bool {
        let systemKeywords = [
            "change system settings",
            "modify network",
            "sudo "
        ]
        return systemKeywords.contains(where: { lower.contains($0) })
    }

    private static func isSafeReadOrQuery(_ lower: String) -> Bool {
        let safePrefixes = [
            "read",
            "show",
            "view",
            "inspect",
            "list",
            "check status",
            "open safari"
        ]
        return safePrefixes.contains(where: { lower.contains($0) })
    }

    private static func extractTargetName(from goal: String, context: PolicyContext?) -> String {
        if let target = context?.resolvedTarget, !target.isEmpty {
            return target
        }
        let lower = goal.lowercased()
        for kw in ["delete ", "remove ", "erase ", "get rid of "] {
            if let range = lower.range(of: kw) {
                let suffix = String(goal[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !suffix.isEmpty {
                    return suffix
                }
            }
        }
        return "the specified files"
    }
}
