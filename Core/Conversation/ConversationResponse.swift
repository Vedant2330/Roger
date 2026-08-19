import Foundation

/// Value representation of Roger's natural conversational response and associated action.
public struct ConversationResponse: Equatable, Sendable {
    /// Action taken by the conversation layer.
    public enum Action: Equatable, Sendable {
        case taskStarted(taskID: UUID)
        case statusAnswered
        case taskCancelled
        case continueHandled
        case noAction
    }

    /// First-person natural text response to be spoken or presented (e.g. "On it, sir. I'm working on that now.").
    public let text: String

    /// Classified intent of the user turn.
    public let intent: ConversationIntent

    /// Associated action taken by the conversation controller.
    public let action: Action

    /// Snapshot of the active task after processing, if applicable.
    public let snapshot: TaskSnapshot?

    public init(
        text: String,
        intent: ConversationIntent,
        action: Action,
        snapshot: TaskSnapshot? = nil
    ) {
        self.text = text
        self.intent = intent
        self.action = action
        self.snapshot = snapshot
    }
}
