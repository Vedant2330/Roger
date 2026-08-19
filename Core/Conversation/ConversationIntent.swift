import Foundation

/// Deterministic classification of a user utterance within Roger's conversation layer.
public enum ConversationIntent: Equatable, Sendable {
    /// Start a new Roger task with the provided query string.
    case startTask(query: String)

    /// Interrogate the status of the current active task locally.
    case statusQuery

    /// Cancel the active Roger task locally.
    case cancelTask

    /// Request to continue or resume active work.
    case continueTask

    /// Unrecognized utterance or fallback.
    case unknown
}
