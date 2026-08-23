import Foundation

/// Single authoritative engine for turn ownership and conversational intent resolution.
/// Combines a deterministic fast safety path (<1ms) with the OmniRoute semantic gateway.
@MainActor
public final class ConversationalEngine {
    public let omniRouteGateway: OmniRouteGateway
    public let turnPlanner: TurnPlanner

    public init(
        omniRouteGateway: OmniRouteGateway = DefaultOmniRouteGateway(),
        turnPlanner: TurnPlanner = TurnPlanner()
    ) {
        self.omniRouteGateway = omniRouteGateway
        self.turnPlanner = turnPlanner
    }

    /// Synchronous deterministic fast path evaluation (<1ms execution).
    /// Evaluates emergency control, cancellation, status queries, and active pending interaction responses.
    public func resolveTurnFastPath(input: String, activeSnapshot: TaskSnapshot?) -> TurnOutcome? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .unknown(rawInput: "")
        }

        let lower = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?,;"))

        // ---------------------------------------------------------------------
        // PRIORITY 1: Emergency Control Override / Cancellation
        // ---------------------------------------------------------------------
        if isCancellation(lower) {
            return .cancellation
        }

        // ---------------------------------------------------------------------
        // PRIORITY 2: Pending Interaction — Clarification Answer
        // ---------------------------------------------------------------------
        if let activeSnapshot, activeSnapshot.state == .waitingForClarification {
            return .clarificationAnswer(text: trimmed)
        }

        // ---------------------------------------------------------------------
        // PRIORITY 3: Pending Interaction — Confirmation Answer
        // ---------------------------------------------------------------------
        if let activeSnapshot, activeSnapshot.state == .waitingForConfirmation {
            if isAffirmativeConfirmation(lower) {
                return .confirmationAnswer(approved: true)
            } else if isNegativeConfirmation(lower) {
                return .confirmationAnswer(approved: false)
            } else {
                // Ambiguous input during confirmation NEVER approves destructive actions automatically!
                return .confirmationAmbiguous
            }
        }

        // ---------------------------------------------------------------------
        // PRIORITY 4: Pending Interaction — Permission Answer
        // ---------------------------------------------------------------------
        if let activeSnapshot, activeSnapshot.state == .waitingForPermission {
            if isNegativeConfirmation(lower) {
                return .permissionAnswer(retry: false)
            } else {
                return .permissionAnswer(retry: true)
            }
        }

        // ---------------------------------------------------------------------
        // PRIORITY 5: Local Status Query & Continuation Commands
        // ---------------------------------------------------------------------
        if isStatusQuery(lower) {
            return .statusResponse
        }

        if isContinuationRequest(lower) {
            return .continuation
        }

        return nil
    }

    /// Asynchronously resolves turn outcome by checking deterministic fast safety path first,
    /// then delegating non-safety inputs to OmniRoute semantic gateway.
    public func resolveTurn(
        input: String,
        activeSnapshot: TaskSnapshot?,
        contextSnapshot: ContextSnapshot? = nil,
        gateway: OmniRouteGateway? = nil,
        conversationID: UUID = UUID(),
        generationID: UUID = UUID()
    ) async -> TurnOutcome {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .unknown(rawInput: "")
        }

        // 1. Fast deterministic safety check
        if let fastOutcome = resolveTurnFastPath(input: trimmed, activeSnapshot: activeSnapshot) {
            return fastOutcome
        }

        // 2. Structural TurnPlanner check for compound turns
        let plan = turnPlanner.planTurn(trimmed)
        if plan.isCompound {
            return .compoundPlan(plan: plan)
        }

        // 2. Build context-ready ConversationRequest for OmniRoute
        let activeSummary: ActiveTaskSummary?
        if let snap = activeSnapshot {
            activeSummary = ActiveTaskSummary(taskID: snap.taskID, state: snap.state.rawValue, goal: nil)
        } else {
            activeSummary = nil
        }

        let pendingState: PendingInteractionState?
        if let snap = activeSnapshot {
            switch snap.state {
            case .waitingForClarification:
                pendingState = PendingInteractionState(kind: "clarification", prompt: snap.clarificationPrompt)
            case .waitingForConfirmation:
                pendingState = PendingInteractionState(kind: "confirmation", prompt: snap.confirmationPrompt)
            case .waitingForPermission:
                pendingState = PendingInteractionState(kind: "permission", prompt: snap.permissionDescription)
            default:
                pendingState = nil
            }
        } else {
            pendingState = nil
        }

        let dialogHistory = contextSnapshot?.dialogHistory ?? []
        let availableReferents = contextSnapshot?.candidateReferents ?? []

        let request = ConversationRequest(
            conversationID: conversationID,
            generationID: generationID,
            userInput: trimmed,
            dialogHistory: dialogHistory,
            activeTaskSummary: activeSummary,
            pendingInteractionState: pendingState,
            availableCapabilities: [
                CapabilityDescription(id: "taskExecution", description: "Execute autonomous multi-step tasks"),
                CapabilityDescription(id: "launchApplication", description: "Launch macOS application"),
                CapabilityDescription(id: "setVolumeLevel", description: "Set audio volume level"),
                CapabilityDescription(id: "lockScreen", description: "Lock screen"),
                CapabilityDescription(id: "captureScreen", description: "Capture screenshot")
            ],
            availableReferents: availableReferents
        )

        let targetGateway = gateway ?? self.omniRouteGateway

        do {
            let decision = try await targetGateway.resolve(request)
            return .omniRouteDecision(decision: decision)
        } catch {
            return .omniRouteFallback(errorText: error.localizedDescription)
        }
    }

    /// Synchronous turn resolution entry point for deterministic fast path evaluation.
    public func resolveTurn(input: String, activeSnapshot: TaskSnapshot?) -> TurnOutcome {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .unknown(rawInput: "")
        }

        // Fast deterministic safety check
        if let fastOutcome = resolveTurnFastPath(input: trimmed, activeSnapshot: activeSnapshot) {
            return fastOutcome
        }

        // Non-safety turns require async OmniRoute resolution
        return .omniRouteFallback(errorText: "OmniRoute gateway requires async evaluation")
    }

    // MARK: - Fast Safety Path Pattern Helpers

    private func isCancellation(_ text: String) -> Bool {
        let cancelPhrases = [
            "stop",
            "cancel",
            "stop working",
            "cancel that",
            "never mind",
            "emergency stop",
            "shut up",
            "abort"
        ]
        return cancelPhrases.contains(text)
    }

    private func isStatusQuery(_ text: String) -> Bool {
        let statusPhrases = [
            "what's the status?",
            "what's the status",
            "what is the status?",
            "what is the status",
            "how's that going?",
            "how's that going",
            "how is it going?",
            "how is it going",
            "how's it going?",
            "how's it going",
            "are you still working?",
            "are you still working",
            "what are you doing?",
            "what are you doing",
            "status",
            "are you working",
            "how's work going"
        ]
        return statusPhrases.contains(text)
    }

    private func isContinuationRequest(_ lower: String) -> Bool {
        let continuationPhrases = [
            "continue",
            "continue the task",
            "keep going",
            "carry on"
        ]
        return continuationPhrases.contains(lower)
    }

    private func isAffirmativeConfirmation(_ lower: String) -> Bool {
        let negativeWords = ["no", "nope", "don't", "cancel", "stop", "reject", "deny"]
        if negativeWords.contains(where: { lower.contains($0) }) {
            return false
        }

        let affirmatives = ["yes", "yeah", "yep", "sure", "go ahead", "do it", "proceed", "that's fine", "confirm", "approved", "yes, go ahead"]
        return affirmatives.contains { lower == $0 || lower.hasPrefix($0 + " ") || lower.hasSuffix(" " + $0) || lower.contains(" " + $0 + " ") }
    }

    private func isNegativeConfirmation(_ lower: String) -> Bool {
        let negatives = ["no", "nope", "don't", "don't do it", "cancel", "stop", "leave it", "reject", "deny"]
        return negatives.contains { lower == $0 || lower.hasPrefix($0 + " ") || lower.hasSuffix(" " + $0) || lower.contains($0) }
    }
}
