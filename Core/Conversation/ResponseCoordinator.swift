import Foundation

/// Component responsible for managing response ownership per turn.
public enum ResponseOwner: String, Equatable, Sendable, CustomStringConvertible {
    case conversationController = "ConversationController"
    case taskManager = "TaskManager"
    case manual = "Manual"

    public var description: String { rawValue }
}

/// Logical turn context tracking single-response ownership, generation identity, and state.
public final class ResponseContext: @unchecked Sendable {
    public let turnID: UUID
    public let generationID: UUID
    public private(set) var taskID: UUID?

    public private(set) var owner: ResponseOwner?
    public private(set) var initialAckEmitted: Bool = false
    public private(set) var finalResponseEmitted: Bool = false
    public private(set) var isCancelled: Bool = false

    public init(turnID: UUID = UUID(), generationID: UUID = UUID(), taskID: UUID? = nil) {
        self.turnID = turnID
        self.generationID = generationID
        self.taskID = taskID
    }

    public func associateTaskID(_ id: UUID) {
        self.taskID = id
    }

    public func registerOwner(_ owner: ResponseOwner) {
        self.owner = owner
    }

    public func markInitialAckEmitted() {
        self.initialAckEmitted = true
    }

    public func markFinalResponseEmitted() {
        self.finalResponseEmitted = true
    }

    public func cancel() {
        self.isCancelled = true
    }
}

/// Authoritative single response owner coordinator for Roger.
/// Ensures exactly one final TTS invocation per logical user turn.
@MainActor
public final class ResponseCoordinator {
    public private(set) var activeContext: ResponseContext?

    public init() {}

    /// Registers a new logical turn with a given generation ID.
    @discardableResult
    public func startTurn(turnID: UUID = UUID(), generationID: UUID) -> ResponseContext {
        if let existing = activeContext {
            existing.cancel()
            print("[ResponseCoordinator] response context cancelled: turn=\(existing.turnID)")
        }
        let context = ResponseContext(turnID: turnID, generationID: generationID)
        activeContext = context
        print("[ResponseCoordinator] turn created: \(turnID)")
        return context
    }

    /// Cancels current response context.
    public func cancelActiveTurn() {
        if let existing = activeContext {
            existing.cancel()
            print("[ResponseCoordinator] response context cancelled: turn=\(existing.turnID)")
            activeContext = nil
        }
    }

    /// Evaluates whether a response from ConversationController should be accepted and spoken.
    public func claimAndAcceptTurnResponse(
        context: ResponseContext,
        taskID: UUID? = nil
    ) -> Bool {
        guard let active = activeContext, active.turnID == context.turnID else {
            print("[ResponseCoordinator] duplicate final response rejected: turn=\(context.turnID)")
            return false
        }
        guard !active.isCancelled else {
            print("[ResponseCoordinator] duplicate final response rejected: turn=\(context.turnID)")
            return false
        }
        if let taskID {
            active.associateTaskID(taskID)
        }
        if active.finalResponseEmitted {
            print("[ResponseCoordinator] duplicate final response rejected: turn=\(context.turnID)")
            return false
        }

        active.registerOwner(.conversationController)
        print("[ResponseCoordinator] response owner registered: turn=\(context.turnID) owner=\(ResponseOwner.conversationController)")

        if active.taskID != nil {
            active.markInitialAckEmitted()
            print("[ResponseCoordinator] task start acknowledgement accepted: turn=\(context.turnID)")
        } else {
            active.markFinalResponseEmitted()
            print("[ResponseCoordinator] final response accepted: turn=\(context.turnID)")
        }
        return true
    }

    /// Evaluates whether a TaskManager event owns and can emit a spoken response.
    public func evaluateTaskEventResponse(
        event: TaskEvent,
        taskID: UUID
    ) -> Bool {
        print("[ResponseCoordinator] task event received: event=\(event.kindName)")

        guard let active = activeContext, !active.isCancelled else {
            print("[ResponseCoordinator] task event does not own response: turn=none")
            return false
        }

        // Check task match if context has a registered task ID
        if let contextTaskID = active.taskID, contextTaskID != taskID {
            print("[ResponseCoordinator] task event does not own response: turn=\(active.turnID)")
            return false
        }

        switch event {
        case .clarificationRequested, .confirmationRequested, .permissionRequired:
            // Legitimate prompts requiring user input
            active.registerOwner(.taskManager)
            print("[ResponseCoordinator] response owner registered: turn=\(active.turnID) owner=\(ResponseOwner.taskManager)")
            print("[ResponseCoordinator] clarification response accepted: turn=\(active.turnID)")
            return true

        case .completed, .completedWithWarning, .failed:
            if active.finalResponseEmitted {
                print("[ResponseCoordinator] task event does not own response: turn=\(active.turnID)")
                return false
            } else {
                active.registerOwner(.taskManager)
                print("[ResponseCoordinator] response owner registered: turn=\(active.turnID) owner=\(ResponseOwner.taskManager)")
                active.markFinalResponseEmitted()
                print("[ResponseCoordinator] final response accepted: turn=\(active.turnID)")
                return true
            }

        default:
            print("[ResponseCoordinator] task event does not own response: turn=\(active.turnID)")
            return false
        }
    }
}

extension TaskEvent {
    var kindName: String {
        switch self {
        case .taskCreated: return "taskCreated"
        case .processStarted: return "processStarted"
        case .sessionAssigned: return "sessionAssigned"
        case .outputReceived: return "outputReceived"
        case .clarificationRequested: return "clarificationRequested"
        case .confirmationRequested: return "confirmationRequested"
        case .permissionRequired: return "permissionRequired"
        case .completedWithWarning: return "completedWithWarning"
        case .completed: return "completed"
        case .failed: return "failed"
        case .processExited: return "processExited"
        case .cancelled: return "cancelled"
        }
    }
}
