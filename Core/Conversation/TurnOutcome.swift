import Foundation

/// Defines the conversational turn resolution decision produced by the `ConversationalEngine`.
/// Decoupled from execution state (`TaskState`).
public enum TurnOutcome: Equatable, Sendable {
    /// Local emergency control or cancellation requested ("stop", "cancel", "shut up").
    case cancellation

    /// Local status query answered from active `TaskSnapshot` ("what's the status?").
    case statusResponse

    /// Request to continue active work ("continue", "continue the task", "keep going").
    case continuation

    /// User answer to a pending clarification prompt.
    case clarificationAnswer(text: String)

    /// User affirmative or negative approval for a pending confirmation prompt.
    case confirmationAnswer(approved: Bool)

    /// User ambiguous response for a pending confirmation prompt (neither clear yes nor no).
    case confirmationAmbiguous

    /// User response to an OS permission requirement.
    case permissionAnswer(retry: Bool)

    /// Social or conversational acknowledgement ("Great Roger", "Thanks", "Awesome", "Cool").
    case socialAcknowledgement(text: String)

    /// Contextual follow-up utterance containing referents ("delete it now", "open it", "fix it").
    case contextualFollowUp(rawInput: String)

    /// Explicit local computer action boundary ("open Safari", "mute volume").
    case computerAction(rawInput: String)

    /// User-triggered screen perception query boundary ("what's on my screen?").
    case visualQuery(prompt: String)

    /// Explicit autonomous execution request to be dispatched to Hermes.
    case newTask(request: String)

    /// General non-task conversational dialogue or query ("what is Docker?").
    case generalConversation(query: String)

    /// Structured OmniRoute decision returned from the semantic understanding layer.
    case omniRouteDecision(decision: ConversationDecision)

    /// Decomposed compound turn plan containing multiple intent items.
    case compoundPlan(plan: TurnPlan)

    /// Graceful fallback outcome when OmniRoute gateway fails, times out, or is unreachable.
    case omniRouteFallback(errorText: String)

    /// Ambiguous or low-confidence input; must not automatically trigger execution.
    case unknown(rawInput: String)
}
