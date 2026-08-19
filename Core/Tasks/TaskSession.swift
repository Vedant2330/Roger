import Foundation

/// Represents a Roger-owned conversational task session.
public struct TaskSession: Identifiable, Sendable, Equatable {
    /// Unique Roger task identifier. Distinct from generationID and hermesSessionID.
    public let taskID: UUID

    /// Voice & speech request generation UUID for protecting asynchronous callbacks.
    public let generationID: UUID

    /// Associated Hermes CLI session identifier (emitted via stderr session_id: <id>).
    public var hermesSessionID: String?

    /// Original prompt / request string submitted by the user.
    public let originalRequest: String

    /// Current lifecycle state of the task.
    public var state: TaskState

    /// Timestamp when the task was created.
    public let startedAt: Date

    /// Timestamp when the task state or summary was last updated.
    public var lastUpdatedAt: Date

    /// Human-readable summary of current activity or status.
    public var activitySummary: String?

    /// Active clarification question from Hermes, if in .waitingForClarification.
    public var clarificationPrompt: String?

    /// Active confirmation prompt from Hermes, if in .waitingForConfirmation.
    public var confirmationPrompt: String?

    /// Description of required macOS system permission, if in .waitingForPermission.
    public var permissionDescription: String?

    /// Optional warning description for completed tasks (e.g., "Completed with a timeout").
    public var warningDescription: String?

    /// Final response text output upon completion.
    public var resultText: String?

    /// Error message string upon failure.
    public var errorText: String?

    public var id: UUID { taskID }

    public init(
        taskID: UUID = UUID(),
        generationID: UUID = UUID(),
        hermesSessionID: String? = nil,
        originalRequest: String,
        state: TaskState = .idle,
        startedAt: Date = Date(),
        lastUpdatedAt: Date = Date(),
        activitySummary: String? = nil,
        clarificationPrompt: String? = nil,
        confirmationPrompt: String? = nil,
        permissionDescription: String? = nil,
        warningDescription: String? = nil,
        resultText: String? = nil,
        errorText: String? = nil
    ) {
        self.taskID = taskID
        self.generationID = generationID
        self.hermesSessionID = hermesSessionID
        self.originalRequest = originalRequest
        self.state = state
        self.startedAt = startedAt
        self.lastUpdatedAt = lastUpdatedAt
        self.activitySummary = activitySummary
        self.clarificationPrompt = clarificationPrompt
        self.confirmationPrompt = confirmationPrompt
        self.permissionDescription = permissionDescription
        self.warningDescription = warningDescription
        self.resultText = resultText
        self.errorText = errorText
    }
}
