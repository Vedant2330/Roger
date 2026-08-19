import Foundation

/// Controls Roger's conversational interaction layer, routing user input to local responses or TaskManager operations.
@Observable
@MainActor
public final class ConversationController {
    /// Associated TaskManager instance owning active task lifecycle.
    public let taskManager: TaskManager

    /// MainActor-isolated context provider for short-term history & referent resolution.
    public let contextManager: ContextManager

    /// Turn ownership and intent resolution engine.
    public let conversationalEngine: ConversationalEngine

    /// OmniRoute semantic understanding gateway.
    public let omniRouteGateway: OmniRouteGateway

    public init(
        taskManager: TaskManager,
        conversationalEngine: ConversationalEngine? = nil,
        omniRouteGateway: OmniRouteGateway? = nil,
        contextManager: ContextManager? = nil
    ) {
        self.taskManager = taskManager
        let gateway = omniRouteGateway ?? DefaultOmniRouteGateway()
        self.omniRouteGateway = gateway
        self.conversationalEngine = conversationalEngine ?? ConversationalEngine(omniRouteGateway: gateway)
        self.contextManager = contextManager ?? ContextManager()
    }

    /// Handles a raw user text turn by resolving turn ownership and returning a conversational response.
    @discardableResult
    public func handleUserInput(_ text: String, generationID: UUID? = nil) async -> ConversationResponse {
        let genID = generationID ?? UUID()
        contextManager.recordUserTurn(text, generationID: genID)
        let contextSnapshot = contextManager.getSnapshot(activeSnapshot: taskManager.activeSnapshot)

        let outcome = await conversationalEngine.resolveTurn(
            input: text,
            activeSnapshot: taskManager.activeSnapshot,
            contextSnapshot: contextSnapshot,
            gateway: omniRouteGateway,
            generationID: genID
        )

        let response: ConversationResponse
        switch outcome {
        case .cancellation:
            if let snapshot = taskManager.activeSnapshot, snapshot.state.isActive {
                let cancelledID = snapshot.taskID
                await taskManager.cancelActiveTask()
                contextManager.recordCancelledTask(taskID: cancelledID)
                let finalSnap = taskManager.activeSnapshot
                let rogerResp = ResponseComposer.compose(
                    input: .taskCancelled(snapshot: finalSnap),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "There's nothing running right now, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .statusResponse:
            let snapshot = taskManager.activeSnapshot
            let rogerResp = ResponseComposer.compose(
                input: .status(snapshot: snapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .statusQuery,
                action: .statusAnswered,
                snapshot: snapshot
            )

        case .continuation:
            if let snapshot = taskManager.activeSnapshot, snapshot.state == .working {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "I'm already working on it, sir.", snapshot: snapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: snapshot
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "There's nothing to continue right now, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .clarificationAnswer(let answerText):
            let resumedSnapshot = await taskManager.resumeActiveTask(with: answerText)
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "Got it, sir. Resuming now.", snapshot: resumedSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .continueTask,
                action: .continueHandled,
                snapshot: resumedSnapshot
            )

        case .confirmationAnswer(let approved):
            if approved {
                let resumedSnapshot = await taskManager.resumeActiveTask(with: "Yes, go ahead.")
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Got it, sir. Proceeding.", snapshot: resumedSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: resumedSnapshot
                )
            } else {
                if let snapshot = taskManager.activeSnapshot {
                    contextManager.recordCancelledTask(taskID: snapshot.taskID)
                }
                await taskManager.cancelActiveTask()
                let finalSnap = taskManager.activeSnapshot
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Understood, sir. Cancelling that action.", snapshot: finalSnap),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap
                )
            }

        case .confirmationAmbiguous:
            let rogerResp = ResponseComposer.compose(
                input: .confirmationPrompt(prompt: "I need a clear yes or no, sir. Should I proceed?", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .continueTask,
                action: .continueHandled,
                snapshot: taskManager.activeSnapshot
            )

        case .permissionAnswer(let retry):
            if retry {
                let resumedSnapshot = await taskManager.resumeActiveTask(with: "Retry permission")
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Retrying permission now, sir.", snapshot: resumedSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: resumedSnapshot
                )
            } else {
                if let snapshot = taskManager.activeSnapshot {
                    contextManager.recordCancelledTask(taskID: snapshot.taskID)
                }
                await taskManager.cancelActiveTask()
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Understood, sir. Cancelling that action.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .socialAcknowledgement(let text):
            let rogerResp = ResponseComposer.compose(
                input: .socialAcknowledgement(userText: text, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .contextualFollowUp(let rawInput):
            let res = contextManager.resolveReferent(pronounOrQuery: rawInput, activeTaskID: taskManager.activeSnapshot?.taskID)
            switch res {
            case .ambiguous(let candidates):
                let replyText = "Did you mean \(candidates[0].displayName) or \(candidates[1].displayName), sir?"
                let rogerResp = ResponseComposer.compose(
                    input: .contextualClarification(prompt: replyText, snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            case .resolved(let referent):
                let context = PolicyContext(resolvedTarget: referent.displayName, userPrompt: rawInput)
                let policyDecision = ActionPolicy.evaluateGoal(rawInput, context: context)
                switch policyDecision {
                case .allow:
                    let goalText = "\(rawInput) \(referent.displayName)"
                    let snapshot = await taskManager.startTask(request: goalText, generationID: genID)
                    let rogerResp = ResponseComposer.compose(
                        input: .taskStarted(request: goalText, snapshot: snapshot),
                        generationID: genID
                    )
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .startTask(query: goalText),
                        action: .taskStarted(taskID: snapshot.taskID),
                        snapshot: snapshot
                    )
                case .confirm(_, let prompt):
                    let goalText = "\(rawInput) \(referent.displayName)"
                    let snapshot = await taskManager.requestConfirmation(request: goalText, prompt: prompt, generationID: genID)
                    let rogerResp = ResponseComposer.compose(
                        input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                        generationID: genID
                    )
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .continueTask,
                        action: .continueHandled,
                        snapshot: snapshot
                    )
                case .deny:
                    let rogerResp = ResponseComposer.compose(
                        input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                }
            case .unresolved:
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "I couldn't find what you're referring to, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .computerAction(let rawInput):
            let policyDecision = ActionPolicy.evaluateGoal(rawInput, context: PolicyContext(userPrompt: rawInput))
            if case .deny = policyDecision {
                let rogerResp = ResponseComposer.compose(
                    input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Direct computer action will be available soon, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .visualQuery:
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "Visual inspection will be available soon, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .newTask(let request):
            let context = PolicyContext(userPrompt: text)
            let policyDecision = ActionPolicy.evaluate(proposal: .taskExecution(goal: request), context: context)
            switch policyDecision {
            case .allow:
                let snapshot = await taskManager.startTask(request: request, generationID: genID)
                contextManager.extractAndRegisterReferents(from: request, taskID: snapshot.taskID)
                let rogerResp = ResponseComposer.compose(
                    input: .taskStarted(request: request, snapshot: snapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .startTask(query: request),
                    action: .taskStarted(taskID: snapshot.taskID),
                    snapshot: snapshot
                )
            case .confirm(_, let prompt):
                let snapshot = await taskManager.requestConfirmation(request: request, prompt: prompt, generationID: genID)
                let rogerResp = ResponseComposer.compose(
                    input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: snapshot
                )
            case .deny:
                let rogerResp = ResponseComposer.compose(
                    input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot
                )
            }

        case .generalConversation:
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "I can help you with desktop actions and autonomous tasks, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .omniRouteDecision(let decision):
            response = await handleOmniRouteDecision(decision, rawUserInput: text, generationID: genID)

        case .omniRouteFallback:
            let rogerResp = ResponseComposer.compose(
                input: .degradedService(errorReason: "Unreachable", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .unknown:
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "I'm not working on anything right now, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )
        }

        contextManager.recordAssistantTurn(response.text, generationID: genID)
        return response
    }

    // MARK: - G.2 Core Execution Boundary Handler

    private func handleOmniRouteDecision(_ decision: ConversationDecision, rawUserInput: String = "", generationID: UUID? = nil) async -> ConversationResponse {
        let genID = generationID ?? UUID()
        // Validate confidence bounds
        guard decision.confidence >= 0.0 && decision.confidence <= 1.0 else {
            let rogerResp = ResponseComposer.compose(
                input: .degradedService(errorReason: "Low confidence", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )
        }

        switch decision.intent {
        case .socialDialogue, .generalKnowledge, .ambiguousQuery:
            // Case A: Conversational Dialogue / Knowledge QA (Zero Hermes tasks!)
            let replyText = decision.conversationalResponse ?? "I'm operating at peak performance, sir. How can I help you today?"
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: replyText, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .executionTaskProposal:
            // Case B: Execution Task Proposal
            if let proposedAction = decision.proposedAction, case .taskExecution(let goal) = proposedAction {
                if let active = taskManager.activeSnapshot, active.state.isActive {
                    // Active task already working -> Reject concurrent task start
                    let rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: "I'm already working on a task, sir.", snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                } else {
                    // Gate task proposal through ActionPolicy
                    let context = PolicyContext(userPrompt: rawUserInput)
                    let policyDecision = ActionPolicy.evaluate(proposal: proposedAction, context: context)
                    switch policyDecision {
                    case .allow:
                        let snapshot = await taskManager.startTask(request: goal, generationID: generationID)
                        contextManager.extractAndRegisterReferents(from: goal, taskID: snapshot.taskID)
                        let rogerResp = ResponseComposer.compose(
                            input: .taskStarted(request: goal, conversationalResponse: decision.conversationalResponse, snapshot: snapshot),
                            generationID: genID
                        )
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .startTask(query: goal),
                            action: .taskStarted(taskID: snapshot.taskID),
                            snapshot: snapshot
                        )
                    case .confirm(_, let prompt):
                        let snapshot = await taskManager.requestConfirmation(request: goal, prompt: prompt, generationID: generationID)
                        let rogerResp = ResponseComposer.compose(
                            input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                            generationID: genID
                        )
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .continueTask,
                            action: .continueHandled,
                            snapshot: snapshot
                        )
                    case .deny:
                        let rogerResp = ResponseComposer.compose(
                            input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                            generationID: genID
                        )
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .unknown,
                            action: .noAction,
                            snapshot: taskManager.activeSnapshot
                        )
                    }
                }
            } else {
                let text = decision.conversationalResponse ?? "I can help you with desktop actions and autonomous tasks, sir."
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: text, snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                return ConversationResponse(
                    rogerResponse: rogerResp,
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
                    let rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: ackText, snapshot: resumedSnapshot),
                        generationID: genID
                    )
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .continueTask,
                        action: .continueHandled,
                        snapshot: resumedSnapshot
                    )
                } else {
                    let rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: "I understand, but there's no pending task waiting for input right now, sir.", snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                }
            } else {
                let resolution = contextManager.resolveReferent(pronounOrQuery: rawUserInput, activeTaskID: taskManager.activeSnapshot?.taskID)
                switch resolution {
                case .ambiguous(let candidates):
                    let text = "Did you mean \(candidates[0].displayName) or \(candidates[1].displayName), sir?"
                    let rogerResp = ResponseComposer.compose(
                        input: .contextualClarification(prompt: text, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                case .resolved(let referent):
                    let goalText = "\(rawUserInput) \(referent.displayName)"
                    let context = PolicyContext(resolvedTarget: referent.displayName, userPrompt: rawUserInput)
                    let policyDecision = ActionPolicy.evaluateGoal(rawUserInput, context: context)
                    switch policyDecision {
                    case .allow:
                        let snapshot = await taskManager.startTask(request: goalText, generationID: genID)
                        let rogerResp = ResponseComposer.compose(
                            input: .taskStarted(request: goalText, conversationalResponse: decision.conversationalResponse, snapshot: snapshot),
                            generationID: genID
                        )
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .startTask(query: goalText),
                            action: .taskStarted(taskID: snapshot.taskID),
                            snapshot: snapshot
                        )
                    case .confirm(_, let prompt):
                        let snapshot = await taskManager.requestConfirmation(request: goalText, prompt: prompt, generationID: genID)
                        let rogerResp = ResponseComposer.compose(
                            input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                            generationID: genID
                        )
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .continueTask,
                            action: .continueHandled,
                            snapshot: snapshot
                        )
                    case .deny:
                        let rogerResp = ResponseComposer.compose(
                            input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                            generationID: genID
                        )
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .unknown,
                            action: .noAction,
                            snapshot: taskManager.activeSnapshot
                        )
                    }
                case .unresolved:
                    let reply = decision.conversationalResponse ?? "I couldn't find what you're referring to, sir."
                    let rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: reply, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot
                    )
                }
            }

        case .systemCapabilityCall:
            let reply = decision.conversationalResponse ?? "Direct computer action will be available soon, sir."
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: reply, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot
            )

        case .statusQuery:
            let snapshot = taskManager.activeSnapshot
            let rogerResp = ResponseComposer.compose(
                input: .status(snapshot: snapshot),
                generationID: genID
            )
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .statusQuery,
                action: .statusAnswered,
                snapshot: snapshot
            )

        case .cancellationRequest:
            if let snapshot = taskManager.activeSnapshot, snapshot.state.isActive {
                await taskManager.cancelActiveTask()
                let finalSnap = taskManager.activeSnapshot
                let rogerResp = ResponseComposer.compose(
                    input: .taskCancelled(snapshot: finalSnap),
                    generationID: genID
                )
                return ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "There's nothing running right now, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                return ConversationResponse(
                    rogerResponse: rogerResp,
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
