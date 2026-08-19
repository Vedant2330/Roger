import Foundation

/// Represents the lifecycle state of a Roger conversational task.
public enum TaskState: String, Codable, Sendable, Equatable, Hashable {
    /// No active task running; ready for input.
    case idle

    /// Hermes execution is active and running asynchronously.
    case working

    /// Hermes requires conversational clarification from the user.
    case waitingForClarification

    /// Hermes requires explicit user confirmation before proceeding.
    case waitingForConfirmation

    /// Task requires a native macOS system permission (e.g. Full Disk Access, Automation).
    case waitingForPermission

    /// Task finished successfully.
    case completed

    /// Task encountered an error.
    case failed

    /// Task was cancelled by the user or Emergency Stop.
    case cancelled

    /// Whether the task is actively executing or awaiting user input/permission.
    public var isActive: Bool {
        switch self {
        case .working, .waitingForClarification, .waitingForConfirmation, .waitingForPermission:
            return true
        case .idle, .completed, .failed, .cancelled:
            return false
        }
    }

    /// Whether the task is awaiting user clarification, confirmation, or permission.
    public var isWaiting: Bool {
        switch self {
        case .waitingForClarification, .waitingForConfirmation, .waitingForPermission:
            return true
        default:
            return false
        }
    }

    /// Whether the task has reached a terminal state.
    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            return true
        case .idle, .working, .waitingForClarification, .waitingForConfirmation, .waitingForPermission:
            return false
        }
    }
}
