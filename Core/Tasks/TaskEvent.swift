import Foundation

/// Domain representation of a task lifecycle event.
public enum TaskEvent: Sendable, Equatable {
    /// Roger created a new task session.
    case taskCreated(taskID: UUID, request: String)

    /// Child process launched for task execution.
    case processStarted(taskID: UUID)

    /// Hermes CLI emitted a session ID via stderr.
    case sessionAssigned(taskID: UUID, hermesSessionID: String)

    /// Text output received from Hermes process stdout.
    case outputReceived(taskID: UUID, text: String)

    /// Hermes requested user clarification.
    case clarificationRequested(taskID: UUID, prompt: String)

    /// Hermes requested user confirmation.
    case confirmationRequested(taskID: UUID, prompt: String)

    /// Task requires macOS system permission.
    case permissionRequired(taskID: UUID, description: String)

    /// Task completed with a warning (e.g. clarification timed out after 120s).
    case completedWithWarning(taskID: UUID, warning: String, resultText: String)

    /// Task completed successfully with final response.
    case completed(taskID: UUID, resultText: String)

    /// Task failed with an error.
    case failed(taskID: UUID, errorText: String)

    /// Hermes process terminated with exit code.
    case processExited(taskID: UUID, exitCode: Int32)

    /// Task was explicitly cancelled.
    case cancelled(taskID: UUID)

    /// Target Roger task ID for this event.
    public var taskID: UUID {
        switch self {
        case .taskCreated(let id, _),
             .processStarted(let id),
             .sessionAssigned(let id, _),
             .outputReceived(let id, _),
             .clarificationRequested(let id, _),
             .confirmationRequested(let id, _),
             .permissionRequired(let id, _),
             .completedWithWarning(let id, _, _),
             .completed(let id, _),
             .failed(let id, _),
             .processExited(let id, _),
             .cancelled(let id):
            return id
        }
    }
}
