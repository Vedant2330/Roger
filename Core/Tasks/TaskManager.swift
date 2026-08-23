import Foundation

/// Manages the Roger task lifecycle, task state machine, and asynchronous transport integration.
@Observable
@MainActor
public final class TaskManager {
    /// Associated Hermes service for executing Hermes transport operations.
    public let hermesService: HermesService

    /// The current active Roger task session, if one exists.
    public private(set) var activeSession: TaskSession?

    /// Optional event closure for external observers (e.g. ConversationController, UI).
    public var onEvent: ((TaskEvent) -> Void)?

    /// Returns an immutable, UI-friendly snapshot of the current active task.
    public var activeSnapshot: TaskSnapshot? {
        guard let activeSession else { return nil }
        return TaskSnapshot(session: activeSession)
    }

    public init(hermesService: HermesService) {
        self.hermesService = hermesService
    }

    public func setActiveSessionForTesting(_ session: TaskSession) {
        self.activeSession = session
    }

    /// Starts a new Roger-owned conversational task.
    /// If an active task is running, it is cancelled before starting the new task.
    @discardableResult
    public func startTask(request: String, generationID: UUID? = nil) async -> TaskSnapshot {
        // Cancel active non-terminal task if present
        if let current = activeSession, current.state.isActive {
            await cancelActiveTask()
        }

        let taskID = UUID()
        let genID = generationID ?? UUID()
        let now = Date()

        let session = TaskSession(
            taskID: taskID,
            generationID: genID,
            hermesSessionID: nil,
            originalRequest: request,
            state: .working,
            startedAt: now,
            lastUpdatedAt: now,
            activitySummary: "Processing request..."
        )

        self.activeSession = session

        let taskCreatedEvent = TaskEvent.taskCreated(taskID: taskID, request: request)
        onEvent?(taskCreatedEvent)

        // Stream transport events asynchronously from HermesService
        let stream = hermesService.streamRequest(request, taskID: taskID)

        Task { @MainActor [weak self] in
            for await transportEvent in stream {
                guard let self else { break }
                self.handleTransportEvent(transportEvent, taskID: taskID)
            }
        }

        return TaskSnapshot(session: session)
    }

    /// Enters `.waitingForConfirmation` state before starting Hermes transport.
    @discardableResult
    public func requestConfirmation(request: String, prompt: String, generationID: UUID? = nil) async -> TaskSnapshot {
        if let current = activeSession, current.state.isActive {
            await cancelActiveTask()
        }

        let taskID = UUID()
        let genID = generationID ?? UUID()
        let now = Date()

        let session = TaskSession(
            taskID: taskID,
            generationID: genID,
            hermesSessionID: nil,
            originalRequest: request,
            state: .waitingForConfirmation,
            startedAt: now,
            lastUpdatedAt: now,
            activitySummary: "Waiting for confirmation...",
            confirmationPrompt: prompt
        )

        self.activeSession = session
        print("[TaskManager] waitingForConfirmation")
        print("[Hermes] launch blocked: awaiting confirmation")
        onEvent?(.confirmationRequested(taskID: taskID, prompt: prompt))
        return TaskSnapshot(session: session)
    }

    /// Resumes the active task by sending user input to the existing Hermes session ID or starting deferred task execution.
    @discardableResult
    public func resumeActiveTask(with query: String) async -> TaskSnapshot? {
        guard var session = activeSession, session.state.isActive else { return nil }

        let taskID = session.taskID
        let isPreExecutionConfirmation = (session.hermesSessionID == nil)
        if isPreExecutionConfirmation {
            print("[Confirmation] approved")
            print("[TaskManager] resuming existing task")
            print("[Hermes] launching approved task")
        }

        session.state = .working
        session.activitySummary = "Resuming task..."
        session.clarificationPrompt = nil
        session.confirmationPrompt = nil
        session.permissionDescription = nil
        session.lastUpdatedAt = Date()

        self.activeSession = session

        // If hermesSessionID is nil (e.g. task transport deferred for pre-execution confirmation), send originalRequest
        let queryToSend = session.hermesSessionID != nil ? query : session.originalRequest
        let stream = hermesService.streamRequest(queryToSend, taskID: taskID)

        Task { @MainActor [weak self] in
            for await transportEvent in stream {
                guard let self else { break }
                self.handleTransportEvent(transportEvent, taskID: taskID)
            }
        }

        return TaskSnapshot(session: session)
    }

    /// Cancels the active task cleanly and idempotently.
    public func cancelActiveTask() async {
        guard var session = activeSession, session.state.isActive else { return }

        let taskID = session.taskID
        session.state = .cancelled
        session.lastUpdatedAt = Date()
        self.activeSession = session

        let cancelEvent = TaskEvent.cancelled(taskID: taskID)
        onEvent?(cancelEvent)

        await hermesService.cancelCurrentRequest()
    }

    // MARK: - Private Transport Event Handler

    private func handleTransportEvent(_ event: HermesTransportEvent, taskID: UUID) {
        // 1. Stale task check: ignore events if active session does not match taskID
        guard var session = activeSession, session.taskID == taskID else {
            return
        }

        // 2. Terminal state check: once a task is completed, failed, or cancelled, do not mutate state
        guard !session.state.isTerminal else {
            return
        }

        let now = Date()
        session.lastUpdatedAt = now

        switch event {
        case .processStarted:
            session.state = .working
            self.activeSession = session
            onEvent?(.processStarted(taskID: taskID))

        case .stderrReceived(let stderrText):
            if let discoveredId = HermesCLITransport.parseSessionId(from: stderrText) {
                session.hermesSessionID = discoveredId
                self.activeSession = session
                onEvent?(.sessionAssigned(taskID: taskID, hermesSessionID: discoveredId))
            }

        case .sessionIdDiscovered(let discoveredId):
            session.hermesSessionID = discoveredId
            self.activeSession = session
            onEvent?(.sessionAssigned(taskID: taskID, hermesSessionID: discoveredId))

        case .stdoutReceived(let stdoutText):
            onEvent?(.outputReceived(taskID: taskID, text: stdoutText))

        case .processExited(let exitCode):
            onEvent?(.processExited(taskID: taskID, exitCode: exitCode))

        case .completed(let response):
            if let id = response.sessionId {
                session.hermesSessionID = id
            }

            let interaction = InteractionClassifier.classify(response.text)
            switch interaction {
            case .completedWithWarning(let warn, let res):
                session.state = .completed
                session.warningDescription = warn
                session.resultText = res
                self.activeSession = session
                onEvent?(.completedWithWarning(taskID: taskID, warning: warn, resultText: res))

            case .clarificationRequested(let prompt):
                session.state = .waitingForClarification
                session.clarificationPrompt = prompt
                self.activeSession = session
                onEvent?(.clarificationRequested(taskID: taskID, prompt: prompt))

            case .confirmationRequested(let prompt):
                session.state = .waitingForConfirmation
                session.confirmationPrompt = prompt
                self.activeSession = session
                onEvent?(.confirmationRequested(taskID: taskID, prompt: prompt))

            case .permissionRequired(let desc):
                session.state = .waitingForPermission
                session.permissionDescription = desc
                self.activeSession = session
                onEvent?(.permissionRequired(taskID: taskID, description: desc))

            case .normalResult:
                session.state = .completed
                session.resultText = response.text
                self.activeSession = session
                onEvent?(.completed(taskID: taskID, resultText: response.text))
            }

        case .failed(let errorReason):
            let interaction = InteractionClassifier.classify(errorReason)
            if case .permissionRequired(let desc) = interaction {
                session.state = .waitingForPermission
                session.permissionDescription = desc
                self.activeSession = session
                onEvent?(.permissionRequired(taskID: taskID, description: desc))
            } else {
                session.state = .failed
                session.errorText = errorReason
                self.activeSession = session
                onEvent?(.failed(taskID: taskID, errorText: errorReason))
            }

        case .cancelled:
            session.state = .cancelled
            self.activeSession = session
            onEvent?(.cancelled(taskID: taskID))
        }
    }
}
