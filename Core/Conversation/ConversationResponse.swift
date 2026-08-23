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

    /// Primary structured Roger output.
    public let rogerResponse: RogerResponse

    /// First-person natural text response to be spoken or presented (e.g. "On it, sir. I'm working on that now.").
    public var text: String {
        rogerResponse.displayText
    }

    /// Classified intent of the user turn.
    public let intent: ConversationIntent

    /// Associated action taken by the conversation controller.
    public let action: Action

    /// Snapshot of the active task after processing, if applicable.
    public let snapshot: TaskSnapshot?

    /// Optional developer routing trace recording decision metadata for Phase II-A observability.
    public let routingTrace: RoutingTrace?

    public init(
        rogerResponse: RogerResponse,
        intent: ConversationIntent,
        action: Action,
        snapshot: TaskSnapshot? = nil,
        routingTrace: RoutingTrace? = nil
    ) {
        self.rogerResponse = rogerResponse
        self.intent = intent
        self.action = action
        self.snapshot = snapshot
        self.routingTrace = routingTrace
    }

    public init(
        text: String,
        intent: ConversationIntent,
        action: Action,
        snapshot: TaskSnapshot? = nil,
        routingTrace: RoutingTrace? = nil
    ) {
        let resp = RogerResponse(
            spokenText: text,
            displayText: text,
            responseType: .conversational,
            followUpContext: snapshot
        )
        self.init(rogerResponse: resp, intent: intent, action: action, snapshot: snapshot, routingTrace: routingTrace)
    }
}
