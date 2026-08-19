import Foundation

/// Value-oriented, UI-friendly immutable snapshot of a task state.
public struct TaskSnapshot: Sendable, Equatable {
    public let taskID: UUID
    public let generationID: UUID
    public let hermesSessionID: String?
    public let originalRequest: String
    public let state: TaskState
    public let startedAt: Date
    public let snapshotDate: Date
    public let activitySummary: String?
    public let clarificationPrompt: String?
    public let confirmationPrompt: String?
    public let permissionDescription: String?
    public let warningDescription: String?
    public let resultText: String?
    public let errorText: String?

    public var elapsedTime: TimeInterval {
        max(0, snapshotDate.timeIntervalSince(startedAt))
    }

    public init(
        taskID: UUID,
        generationID: UUID,
        hermesSessionID: String?,
        originalRequest: String,
        state: TaskState,
        startedAt: Date,
        snapshotDate: Date = Date(),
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
        self.snapshotDate = snapshotDate
        self.activitySummary = activitySummary
        self.clarificationPrompt = clarificationPrompt
        self.confirmationPrompt = confirmationPrompt
        self.permissionDescription = permissionDescription
        self.warningDescription = warningDescription
        self.resultText = resultText
        self.errorText = errorText
    }

    public init(session: TaskSession, snapshotDate: Date = Date()) {
        self.init(
            taskID: session.taskID,
            generationID: session.generationID,
            hermesSessionID: session.hermesSessionID,
            originalRequest: session.originalRequest,
            state: session.state,
            startedAt: session.startedAt,
            snapshotDate: snapshotDate,
            activitySummary: session.activitySummary,
            clarificationPrompt: session.clarificationPrompt,
            confirmationPrompt: session.confirmationPrompt,
            permissionDescription: session.permissionDescription,
            warningDescription: session.warningDescription,
            resultText: session.resultText,
            errorText: session.errorText
        )
    }
}
