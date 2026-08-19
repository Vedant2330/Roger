import Foundation

/// Controls Roger's conversational interaction layer, routing user input to local responses or TaskManager operations.
@Observable
@MainActor
public final class ConversationController {
    /// Associated TaskManager instance owning active task lifecycle.
    public let taskManager: TaskManager

    /// Turn ownership and intent resolution engine.
    public let conversationalEngine: ConversationalEngine

    /// OmniRoute semantic understanding gateway.
    public let omniRouteGateway: OmniRouteGateway

    public init(
        taskManager: TaskManager,
        conversationalEngine: ConversationalEngine? = nil,
        omniRouteGateway: OmniRouteGateway? = nil
    ) {
        self.taskManager = taskManager
        let gateway = omniRouteGateway ?? DefaultOmniRouteGateway()
        self.omniRouteGateway = gateway
        self.conversationalEngine = conversationalEngine ?? ConversationalEngine(omniRouteGateway: gateway)
    }

    /// Handles a raw user text turn by resolving turn ownership and returning a conversational response.
    @discardableResult
    public func handleUserInput(_ text: String, generationID: UUID? = nil) async -> ConversationResponse {
        let outcome = await conversationalEngine.resolveTurn(
            input: text,
            activeSnapshot: taskManager.activeSnapshot,
            gateway: omniRouteGateway,
            generationID: generationID ?? UUID()
        )

        switch outcome {
        case .cancellation:
            if let snapshot = taskManager.activeSnapshot, snapshot.state.isActive {
                await taskManager.cancelActiveTask()
                let finalSnap = taskManager.activeSnapshot
                return ConversationResponse(
                    text: "Stopping now, sir.",
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap
                )
            } else {
                return ConversationResponse(
                    text: "There's nothing running right now, sir.",
                    intent: .cancelTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .statusResponse:
            let snapshot = taskManager.activeSnapshot
            let textResponse = generateStatusResponse(from: snapshot)
            return ConversationResponse(
                text: textResponse,
                intent: .statusQuery,
                action: .statusAnswered,
                snapshot: snapshot
            )

        case .continuation:
            if let snapshot = taskManager.activeSnapshot, snapshot.state == .working {
                return ConversationResponse(
                    text: "I'm already working on it, sir.",
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: snapshot
                )
            } else {
                return ConversationResponse(
                    text: "There's nothing to continue right now, sir.",
                    intent: .continueTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .clarificationAnswer(let answerText):
            let resumedSnapshot = await taskManager.resumeActiveTask(with: answerText)
            return ConversationResponse(
                text: "Got it, sir. Resuming now.",
                intent: .continueTask,
                action: .continueHandled,
                snapshot: resumedSnapshot
            )

        case .confirmationAnswer(let approved):
            if approved {
                let resumedSnapshot = await taskManager.resumeActiveTask(with: "Yes, go ahead.")
                return ConversationResponse(
                    text: "Got it, sir. Proceeding.",
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: resumedSnapshot
                )
            } else {
                await taskManager.cancelActiveTask()
                let finalSnap = taskManager.activeSnapshot
                return ConversationResponse(
                    text: "Understood, sir. Cancelling that action.",
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap
                )
            }

        case .confirmationAmbiguous:
            return ConversationResponse(
                text: "I need a clear yes or no, sir. Should I proceed?",
                intent: .continueTask,
                action: .continueHandled,
                snapshot: taskManager.activeSnapshot
            )

        case .permissionAnswer(let retry):
            if retry {
                let resumedSnapshot = await taskManager.resumeActiveTask(with: "Retry permission")
                return ConversationResponse(
                    text: "Retrying permission now, sir.",
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: resumedSnapshot
                )
            } else {
                await taskManager.cancelActiveTask()
                return ConversationResponse(
                    text: "Understood, sir. Cancelling that action.",
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .socialAcknowledgement(let text):
            let responseText = generateSocialResponse(for: text)
            return ConversationResponse(
                text: responseText,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .contextualFollowUp:
            return ConversationResponse(
                text: "I understand you're referring to that, sir, but contextual referent resolution is not enabled yet.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .computerAction:
            return ConversationResponse(
                text: "Direct computer action will be available soon, sir.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .visualQuery:
            return ConversationResponse(
                text: "Visual inspection will be available soon, sir.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .newTask(let request):
            let ackText = generateAcknowledgement(for: request)
            let snapshot = await taskManager.startTask(request: request, generationID: generationID)
            return ConversationResponse(
                text: ackText,
                intent: .startTask(query: request),
                action: .taskStarted(taskID: snapshot.taskID),
                snapshot: snapshot
            )

        case .generalConversation:
            return ConversationResponse(
                text: "I can help you with desktop actions and autonomous tasks, sir.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .omniRouteDecision(let decision):
            return await handleOmniRouteDecision(decision, generationID: generationID)

        case .omniRouteFallback:
            return ConversationResponse(
                text: "I couldn't reach my conversational engine right now, sir, but safety controls remain active.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .unknown:
            return ConversationResponse(
                text: "I'm not working on anything right now, sir.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )
        }
    }

    // MARK: - G.2 Core Execution Boundary Handler

    private func handleOmniRouteDecision(_ decision: ConversationDecision, generationID: UUID? = nil) async -> ConversationResponse {
        // Validate confidence bounds
        guard decision.confidence >= 0.0 && decision.confidence <= 1.0 else {
            return ConversationResponse(
                text: "I couldn't reach my conversational engine right now, sir, but safety controls remain active.",
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )
        }

        switch decision.intent {
        case .socialDialogue, .generalKnowledge, .ambiguousQuery:
            // Case A: Conversational Dialogue / Knowledge QA (Zero Hermes tasks!)
            let replyText = decision.conversationalResponse ?? "I'm operating at peak performance, sir. How can I help you today?"
            return ConversationResponse(
                text: replyText,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .executionTaskProposal:
            // Case B: Execution Task Proposal
            if let proposedAction = decision.proposedAction, case .taskExecution(let goal) = proposedAction {
                if let active = taskManager.activeSnapshot, active.state.isActive {
                    // Active task already working -> Reject concurrent task start
                    return ConversationResponse(
                        text: "I'm already working on a task, sir.",
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                } else {
                    // Start new task through TaskManager (TaskManager authoritatively generates taskID)
                    let ackText = decision.conversationalResponse ?? generateAcknowledgement(for: goal)
                    let snapshot = await taskManager.startTask(request: goal, generationID: generationID)
                    return ConversationResponse(
                        text: ackText,
                        intent: .startTask(query: goal),
                        action: .taskStarted(taskID: snapshot.taskID),
                        snapshot: snapshot
                    )
                }
            } else {
                let text = decision.conversationalResponse ?? "I can help you with desktop actions and autonomous tasks, sir."
                return ConversationResponse(
                    text: text,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .contextualFollowUp:
            // Case C: Contextual Follow-Up / Resume Pending Interaction
            if let proposedAction = decision.proposedAction, case .resolvePendingInteraction(let userInput) = proposedAction {
                if let active = taskManager.activeSnapshot, active.state.isWaiting {
                    let resumedSnapshot = await taskManager.resumeActiveTask(with: userInput)
                    let ackText = decision.conversationalResponse ?? "Got it, sir. Resuming now."
                    return ConversationResponse(
                        text: ackText,
                        intent: .continueTask,
                        action: .continueHandled,
                        snapshot: resumedSnapshot
                    )
                } else {
                    return ConversationResponse(
                        text: "I understand, but there's no pending task waiting for input right now, sir.",
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                }
            } else {
                let reply = decision.conversationalResponse ?? "I understand you're referring to that, sir, but contextual referent resolution is not enabled yet."
                return ConversationResponse(
                    text: reply,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .systemCapabilityCall:
            let reply = decision.conversationalResponse ?? "Direct computer action will be available soon, sir."
            return ConversationResponse(
                text: reply,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .statusQuery:
            let snapshot = taskManager.activeSnapshot
            let textResponse = generateStatusResponse(from: snapshot)
            return ConversationResponse(
                text: textResponse,
                intent: .statusQuery,
                action: .statusAnswered,
                snapshot: snapshot
            )

        case .cancellationRequest:
            if let snapshot = taskManager.activeSnapshot, snapshot.state.isActive {
                await taskManager.cancelActiveTask()
                return ConversationResponse(
                    text: "Stopping now, sir.",
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: taskManager.activeSnapshot
                )
            } else {
                return ConversationResponse(
                    text: "There's nothing running right now, sir.",
                    intent: .cancelTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }
        }
    }

    // MARK: - Response Generators

    private func generateAcknowledgement(for query: String) -> String {
        "On it, sir. I'm working on that now."
    }

    private func generateSocialResponse(for text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("thanks") || lower.contains("thank you") {
            return "You're welcome, sir."
        }
        return "Glad to help, sir."
    }

    private func generateStatusResponse(from snapshot: TaskSnapshot?) -> String {
        guard let snapshot else {
            return "I'm not working on anything right now, sir."
        }

        switch snapshot.state {
        case .working:
            let elapsed = Int(snapshot.elapsedTime)
            if elapsed > 5 {
                return "I'm still working on it, sir. I've been working for about \(elapsed) seconds."
            } else {
                return "I'm still working on it, sir."
            }

        case .waitingForClarification:
            if let prompt = snapshot.clarificationPrompt, !prompt.isEmpty {
                return "I'm waiting for your answer, sir. \(prompt)"
            }
            return "I'm waiting for your answer, sir."

        case .waitingForConfirmation:
            if let prompt = snapshot.confirmationPrompt, !prompt.isEmpty {
                return "I'm waiting for your confirmation, sir. \(prompt)"
            }
            return "I'm waiting for your confirmation before I proceed, sir."

        case .waitingForPermission:
            if let desc = snapshot.permissionDescription, !desc.isEmpty {
                return "I'm waiting for permission, sir. \(desc)"
            }
            return "I'm waiting for permission to access that location, sir."

        case .completed:
            return "It's done, sir."

        case .failed:
            return "I couldn't complete it, sir."

        case .cancelled:
            return "I stopped it, sir."

        case .idle:
            return "I'm not working on anything right now, sir."
        }
    }
}
