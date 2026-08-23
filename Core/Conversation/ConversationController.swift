import Foundation
import AppKit
import Vision
import ScreenCaptureKit

/// Controls Roger's conversational interaction layer, routing user input to local responses or TaskManager operations.
@Observable
@MainActor
open class ConversationController {
    /// Associated TaskManager instance owning active task lifecycle.
    public let taskManager: TaskManager

    /// MainActor-isolated context provider for short-term history & referent resolution.
    public let contextManager: ContextManager

    /// Turn ownership and intent resolution engine.
    public let conversationalEngine: ConversationalEngine

    /// OmniRoute semantic understanding gateway.
    public let omniRouteGateway: OmniRouteGateway

    /// Observable callback for developer routing traces.
    public var onTraceEmitted: ((RoutingTrace) -> Void)?

    /// The most recent routing trace recorded during turn resolution.
    public private(set) var lastTrace: RoutingTrace?

    public typealias DirectActionExecutor = @Sendable (DirectActionKind, String, [String: String]) async -> DirectActionResult
    public typealias ScreenCaptureHandler = @Sendable () async throws -> CGImage

    private let directActionExecutor: DirectActionExecutor
    private let screenCaptureHandler: ScreenCaptureHandler

    public let visualActionExecutor: VisualActionExecutorProtocol

    public let multimodalVisionGateway: MultimodalVisionGatewayProtocol

    public init(
        taskManager: TaskManager,
        conversationalEngine: ConversationalEngine? = nil,
        omniRouteGateway: OmniRouteGateway? = nil,
        contextManager: ContextManager? = nil,
        directActionExecutor: DirectActionExecutor? = nil,
        visualActionExecutor: VisualActionExecutorProtocol? = nil,
        multimodalVisionGateway: MultimodalVisionGatewayProtocol? = nil,
        screenCaptureHandler: ScreenCaptureHandler? = nil
    ) {
        self.taskManager = taskManager
        let gateway = omniRouteGateway ?? DefaultOmniRouteGateway()
        self.omniRouteGateway = gateway
        self.conversationalEngine = conversationalEngine ?? ConversationalEngine(omniRouteGateway: gateway)
        self.contextManager = contextManager ?? ContextManager()
        self.directActionExecutor = directActionExecutor ?? { kind, target, arguments in
            await DirectActionEngine.execute(kind: kind, target: target, arguments: arguments)
        }
        self.visualActionExecutor = visualActionExecutor ?? VisualActionExecutor()
        self.multimodalVisionGateway = multimodalVisionGateway ?? DefaultMultimodalVisionGateway()
        if let screenCaptureHandler {
            self.screenCaptureHandler = screenCaptureHandler
        } else {
            self.screenCaptureHandler = { [weak taskManager] in
                _ = taskManager
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let rogerPID = ProcessInfo.processInfo.processIdentifier
                let rogerWindows = content.windows.filter { $0.owningApplication?.processID == rogerPID }

                let mainDisplayID = CGMainDisplayID()
                guard let targetDisplay = content.displays.first(where: { $0.displayID == mainDisplayID }) ?? content.displays.first else {
                    throw NSError(domain: "ScreenCaptureKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "No active screen display available"])
                }

                let filter = SCContentFilter(display: targetDisplay, excludingWindows: rogerWindows)
                let config = SCStreamConfiguration()
                config.width = targetDisplay.width
                config.height = targetDisplay.height
                config.showsCursor = false

                return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            }
        }
    }

    @discardableResult
    private func recordTrace(
        request: String,
        intent: SystemIntentCategory,
        risk: ActionRisk = .safe,
        route: RoutingCategory,
        executor: RoutingExecutor,
        verification: String = "passed",
        metrics: PhaseIIIDMetrics? = nil
    ) -> RoutingTrace {
        let trace = RoutingTrace(
            request: request,
            intent: intent,
            risk: risk,
            route: route,
            executor: executor,
            verification: verification,
            metrics: metrics
        )
        self.lastTrace = trace
        self.onTraceEmitted?(trace)
        return trace
    }

    /// Handles a raw user text turn by resolving turn ownership and returning a conversational response.
    @discardableResult
    open func handleUserInput(_ text: String, generationID: UUID? = nil) async -> ConversationResponse {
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
        case .compoundPlan(let plan):
            var conversationalText: String? = nil
            var actionResponse: ConversationResponse? = nil

            for intentItem in plan.intents {
                switch intentItem.categoryHint {
                case .conversational:
                    let lowerRaw = intentItem.rawText.lowercased()
                    if lowerRaw.contains("what can you do") || lowerRaw.contains("what are your capabilities") || lowerRaw.contains("tell me what you can do") {
                        conversationalText = "I can help you with desktop actions and autonomous tasks, sir."
                    } else {
                        let req = ConversationRequest(
                            conversationID: UUID(),
                            generationID: genID,
                            userInput: intentItem.rawText,
                            dialogHistory: contextSnapshot.dialogHistory
                        )
                        if let decision = try? await omniRouteGateway.resolve(req) {
                            conversationalText = decision.conversationalResponse ?? "I can help you with desktop actions and autonomous tasks, sir."
                        } else {
                            conversationalText = "I can help you with desktop actions and autonomous tasks, sir."
                        }
                    }

                case .directAction, .visualAction, .agenticTask:
                    let reqText = intentItem.rawText
                    if ConversationController.isFolderCreationMissingName(goal: reqText) {
                        let snapshot = await createPreExecutionClarificationSession(request: reqText, prompt: "What would you like to name it?", generationID: genID)
                        let combinedMsg: String
                        if let convText = conversationalText {
                            combinedMsg = "\(convText) What would you like to name it?"
                        } else {
                            combinedMsg = "What would you like to name it?"
                        }
                        let rogerResp = ResponseComposer.compose(
                            input: .clarificationPrompt(prompt: combinedMsg, snapshot: snapshot),
                            generationID: genID
                        )
                        let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .safe, route: .agenticTask, executor: .policyGate, verification: "clarification_required")
                        actionResponse = ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .startTask(query: reqText),
                            action: .continueHandled,
                            snapshot: snapshot,
                            routingTrace: trace
                        )
                    } else {
                        let context = PolicyContext(userPrompt: reqText)
                        let policyDecision = ActionPolicy.evaluate(proposal: .taskExecution(goal: reqText), context: context)
                        switch policyDecision {
                        case .allow:
                            let snapshot = await taskManager.startTask(request: reqText, generationID: genID)
                            contextManager.extractAndRegisterReferents(from: reqText, taskID: snapshot.taskID)
                            let combinedMsg: String
                            if let convText = conversationalText {
                                combinedMsg = "\(convText) On it, sir. I'm working on that now."
                            } else {
                                combinedMsg = "On it, sir. I'm working on that now."
                            }
                            let rogerResp = ResponseComposer.compose(
                                input: .taskStarted(request: reqText, conversationalResponse: combinedMsg, snapshot: snapshot),
                                generationID: genID
                            )
                            let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .lowRisk, route: .agenticTask, executor: .hermes)
                            actionResponse = ConversationResponse(
                                rogerResponse: rogerResp,
                                intent: .startTask(query: reqText),
                                action: .taskStarted(taskID: snapshot.taskID),
                                snapshot: snapshot,
                                routingTrace: trace
                            )
                        case .confirm(_, let prompt):
                            let snapshot = await taskManager.requestConfirmation(request: reqText, prompt: prompt, generationID: genID)
                            let rogerResp = ResponseComposer.compose(
                                input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                                generationID: genID
                            )
                            let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .highRisk, route: .destructiveAction, executor: .policyGate, verification: "confirmation_required")
                            actionResponse = ConversationResponse(
                                rogerResponse: rogerResp,
                                intent: .continueTask,
                                action: .continueHandled,
                                snapshot: snapshot,
                                routingTrace: trace
                            )
                        case .deny:
                            let rogerResp = ResponseComposer.compose(
                                input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                                generationID: genID
                            )
                            let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .critical, route: .destructiveAction, executor: .policyGate, verification: "denied")
                            actionResponse = ConversationResponse(
                                rogerResponse: rogerResp,
                                intent: .unknown,
                                action: .noAction,
                                snapshot: taskManager.activeSnapshot,
                                routingTrace: trace
                            )
                        }
                    }
                }
            }

            if let actionResponse {
                response = actionResponse
            } else if let convText = conversationalText {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: convText, snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .generalKnowledge, risk: .safe, route: .conversation, executor: .localConversation)
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "I completed that, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .generalKnowledge, risk: .safe, route: .conversation, executor: .localConversation)
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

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
                let trace = recordTrace(request: text, intent: .cancellationRequest, risk: .safe, route: .conversation, executor: .localConversation)
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap,
                    routingTrace: trace
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "There's nothing running right now, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .cancellationRequest, risk: .safe, route: .conversation, executor: .localConversation)
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

        case .statusResponse:
            let snapshot = taskManager.activeSnapshot
            let rogerResp = ResponseComposer.compose(
                input: .status(snapshot: snapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .statusQuery, risk: .safe, route: .conversation, executor: .localConversation)
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .statusQuery,
                action: .statusAnswered,
                snapshot: snapshot,
                routingTrace: trace
            )

        case .continuation:
            if let snapshot = taskManager.activeSnapshot, snapshot.state == .working {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "I'm already working on it, sir.", snapshot: snapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation)
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: snapshot,
                    routingTrace: trace
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "There's nothing to continue right now, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation)
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

        case .clarificationAnswer(let answerText):
            if let session = taskManager.activeSession, session.hermesSessionID == nil {
                let lower = session.originalRequest.lowercased()
                if (lower.contains("folder") || lower.contains("directory")) && !lower.contains("named") && !lower.contains("called") {
                    let combinedRequest: String
                    let lowerAns = answerText.lowercased()
                    if lowerAns.hasPrefix("named ") || lowerAns.hasPrefix("called ") || lowerAns.hasPrefix("name it ") || lowerAns.hasPrefix("call it ") {
                        combinedRequest = "\(session.originalRequest) \(answerText)"
                    } else {
                        combinedRequest = "\(session.originalRequest) named \(answerText)"
                    }
                    let updatedSession = TaskSession(
                        taskID: session.taskID,
                        generationID: session.generationID,
                        hermesSessionID: session.hermesSessionID,
                        originalRequest: combinedRequest,
                        state: session.state,
                        startedAt: session.startedAt,
                        lastUpdatedAt: Date(),
                        activitySummary: session.activitySummary,
                        clarificationPrompt: session.clarificationPrompt,
                        confirmationPrompt: session.confirmationPrompt,
                        permissionDescription: session.permissionDescription,
                        warningDescription: session.warningDescription,
                        resultText: session.resultText,
                        errorText: session.errorText
                    )
                    taskManager.setActiveSessionForTesting(updatedSession)
                }
            }
            let resumedSnapshot = await taskManager.resumeActiveTask(with: answerText)
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "Got it, sir. Resuming now.", snapshot: resumedSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .safe, route: .agenticTask, executor: .hermes)
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .continueTask,
                action: .continueHandled,
                snapshot: resumedSnapshot,
                routingTrace: trace
            )

        case .confirmationAnswer(let approved):
            if approved {
                let resumedSnapshot = await taskManager.resumeActiveTask(with: "Yes, go ahead.")
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Got it, sir. Proceeding.", snapshot: resumedSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .highRisk, route: .confirmationRequired, executor: .policyGate, verification: "approved")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: resumedSnapshot,
                    routingTrace: trace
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
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .highRisk, route: .confirmationRequired, executor: .policyGate, verification: "rejected")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap,
                    routingTrace: trace
                )
            }

        case .confirmationAmbiguous:
            let rogerResp = ResponseComposer.compose(
                input: .confirmationPrompt(prompt: "I need a clear yes or no, sir. Should I proceed?", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .highRisk, route: .confirmationRequired, executor: .policyGate, verification: "ambiguous")
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .continueTask,
                action: .continueHandled,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )

        case .permissionAnswer(let retry):
            if retry {
                let resumedSnapshot = await taskManager.resumeActiveTask(with: "Retry permission")
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "Retrying permission now, sir.", snapshot: resumedSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .lowRisk, route: .confirmationRequired, executor: .policyGate, verification: "retry")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .continueTask,
                    action: .continueHandled,
                    snapshot: resumedSnapshot,
                    routingTrace: trace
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
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .lowRisk, route: .confirmationRequired, executor: .policyGate, verification: "cancelled")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

        case .socialAcknowledgement(let text):
            let rogerResp = ResponseComposer.compose(
                input: .socialAcknowledgement(userText: text, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .socialDialogue, risk: .safe, route: .conversation, executor: .localConversation)
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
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
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation, verification: "ambiguous_referent")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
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
                    let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .lowRisk, route: .agenticTask, executor: .hermes)
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .startTask(query: goalText),
                        action: .taskStarted(taskID: snapshot.taskID),
                        snapshot: snapshot,
                        routingTrace: trace
                    )
                case .confirm(_, let prompt):
                    let goalText = "\(rawInput) \(referent.displayName)"
                    let snapshot = await taskManager.requestConfirmation(request: goalText, prompt: prompt, generationID: genID)
                    let rogerResp = ResponseComposer.compose(
                        input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                        generationID: genID
                    )
                    let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .highRisk, route: .destructiveAction, executor: .policyGate, verification: "confirmation_required")
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .continueTask,
                        action: .continueHandled,
                        snapshot: snapshot,
                        routingTrace: trace
                    )
                case .deny:
                    let rogerResp = ResponseComposer.compose(
                        input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .critical, route: .destructiveAction, executor: .policyGate, verification: "denied")
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot,
                        routingTrace: trace
                    )
                }
            case .unresolved:
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "I couldn't find what you're referring to, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation, verification: "unresolved_referent")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

        case .computerAction(let rawInput):
            let policyDecision = ActionPolicy.evaluateGoal(rawInput, context: PolicyContext(userPrompt: rawInput))
            if case .deny = policyDecision {
                let rogerResp = ResponseComposer.compose(
                    input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .systemCapabilityCall, risk: .critical, route: .directAction, executor: .policyGate, verification: "denied")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            } else {
                let result = await executeDirectActionFromText(rawInput)
                let rogerResp: RogerResponse
                if result.success {
                    rogerResp = ResponseComposer.compose(
                        input: .taskCompleted(resultText: result.resultText, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                } else {
                    rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: result.resultText, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                }
                let trace = recordTrace(request: text, intent: .systemCapabilityCall, risk: .safe, route: .directAction, executor: .directTool, verification: result.success ? "passed" : "failed")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

        case .visualQuery(let prompt):
            response = await handleVisualInspection(prompt: prompt, rawUserInput: text, genID: genID)

        case .newTask(let request):
            if ConversationController.isFolderCreationMissingName(goal: request) {
                let snapshot = await createPreExecutionClarificationSession(request: request, prompt: "What would you like to name it?", generationID: genID)
                let rogerResp = ResponseComposer.compose(
                    input: .clarificationPrompt(prompt: "What would you like to name it?", snapshot: snapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .safe, route: .agenticTask, executor: .policyGate, verification: "clarification_required")
                response = ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .startTask(query: request),
                    action: .continueHandled,
                    snapshot: snapshot,
                    routingTrace: trace
                )
            } else {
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
                    let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .lowRisk, route: .agenticTask, executor: .hermes)
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .startTask(query: request),
                        action: .taskStarted(taskID: snapshot.taskID),
                        snapshot: snapshot,
                        routingTrace: trace
                    )
                case .confirm(_, let prompt):
                    let snapshot = await taskManager.requestConfirmation(request: request, prompt: prompt, generationID: genID)
                    let rogerResp = ResponseComposer.compose(
                        input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                        generationID: genID
                    )
                    let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .highRisk, route: .destructiveAction, executor: .policyGate, verification: "confirmation_required")
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .continueTask,
                        action: .continueHandled,
                        snapshot: snapshot,
                        routingTrace: trace
                    )
                case .deny:
                    let rogerResp = ResponseComposer.compose(
                        input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    let trace = recordTrace(request: text, intent: .executionTaskProposal, risk: .critical, route: .destructiveAction, executor: .policyGate, verification: "denied")
                    response = ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot,
                        routingTrace: trace
                    )
                }
            }

        case .generalConversation:
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "I can help you with desktop actions and autonomous tasks, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .generalKnowledge, risk: .safe, route: .conversation, executor: .localConversation)
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )

        case .omniRouteDecision(let decision):
            response = await handleOmniRouteDecision(decision, rawUserInput: text, generationID: genID)

        case .omniRouteFallback:
            let rogerResp = ResponseComposer.compose(
                input: .degradedService(errorReason: "Unreachable", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .ambiguousQuery, risk: .safe, route: .conversation, executor: .localConversation, verification: "fallback")
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )

        case .unknown:
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: "I'm not working on anything right now, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: text, intent: .ambiguousQuery, risk: .safe, route: .conversation, executor: .localConversation)
            response = ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )
        }

        let finalResponse: ConversationResponse
        if response.routingTrace == nil, let trace = lastTrace {
            finalResponse = ConversationResponse(
                rogerResponse: response.rogerResponse,
                intent: response.intent,
                action: response.action,
                snapshot: response.snapshot,
                routingTrace: trace
            )
        } else {
            finalResponse = response
        }

        contextManager.recordAssistantTurn(finalResponse.text, generationID: genID)
        return finalResponse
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
            let trace = recordTrace(request: rawUserInput, intent: .ambiguousQuery, risk: .safe, route: .conversation, executor: .localConversation, verification: "low_confidence")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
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
            let trace = recordTrace(request: rawUserInput, intent: decision.intent, risk: .safe, route: .conversation, executor: .localConversation)
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )

        case .executionTaskProposal:
            // Case B: Execution Task Proposal
            if isVisualQuery(rawUserInput) {
                return await handleVisualInspection(prompt: rawUserInput, rawUserInput: rawUserInput, genID: genID)
            }
            if isVisualActionRequest(rawUserInput) {
                return await handleVisualAction(requestText: rawUserInput, rawUserInput: rawUserInput, genID: genID)
            }

            if let proposedAction = decision.proposedAction {
                switch proposedAction {
                case .visualInspection(let prompt):
                    return await handleVisualInspection(prompt: prompt, rawUserInput: rawUserInput, genID: genID)

                case .taskExecution(let goal):
                    if isVisualQuery(goal) {
                        return await handleVisualInspection(prompt: goal, rawUserInput: rawUserInput, genID: genID)
                    } else if isVisualActionRequest(goal) {
                        return await handleVisualAction(requestText: goal, rawUserInput: rawUserInput, genID: genID)
                    }

                    if ConversationController.isFolderCreationMissingName(goal: goal) {
                        let snapshot = await createPreExecutionClarificationSession(request: goal, prompt: "What would you like to name it?", generationID: genID)
                        let rogerResp = ResponseComposer.compose(
                            input: .clarificationPrompt(prompt: "What would you like to name it?", snapshot: snapshot),
                            generationID: genID
                        )
                        let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .safe, route: .agenticTask, executor: .policyGate, verification: "clarification_required")
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .startTask(query: goal),
                            action: .continueHandled,
                            snapshot: snapshot,
                            routingTrace: trace
                        )
                    }

                    if let active = taskManager.activeSnapshot, active.state.isActive {
                        // Active task already working -> Reject concurrent task start
                        let rogerResp = ResponseComposer.compose(
                            input: .generalConversation(text: "I'm already working on a task, sir.", snapshot: taskManager.activeSnapshot),
                            generationID: genID
                        )
                        let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .safe, route: .conversation, executor: .localConversation, verification: "rejected_active_task")
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .unknown,
                            action: .noAction,
                            snapshot: taskManager.activeSnapshot,
                            routingTrace: trace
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
                            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .lowRisk, route: .agenticTask, executor: .hermes)
                            return ConversationResponse(
                                rogerResponse: rogerResp,
                                intent: .startTask(query: goal),
                                action: .taskStarted(taskID: snapshot.taskID),
                                snapshot: snapshot,
                                routingTrace: trace
                            )
                        case .confirm(_, let prompt):
                            let snapshot = await taskManager.requestConfirmation(request: goal, prompt: prompt, generationID: generationID)
                            let rogerResp = ResponseComposer.compose(
                                input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                                generationID: genID
                            )
                            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .highRisk, route: .destructiveAction, executor: .policyGate, verification: "confirmation_required")
                            return ConversationResponse(
                                rogerResponse: rogerResp,
                                intent: .continueTask,
                                action: .continueHandled,
                                snapshot: snapshot,
                                routingTrace: trace
                            )
                        case .deny:
                            let rogerResp = ResponseComposer.compose(
                                input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                                generationID: genID
                            )
                            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .critical, route: .destructiveAction, executor: .policyGate, verification: "denied")
                            return ConversationResponse(
                                rogerResponse: rogerResp,
                                intent: .unknown,
                                action: .noAction,
                                snapshot: taskManager.activeSnapshot,
                                routingTrace: trace
                            )
                        }
                    }

                case .systemCapability(let capID, let args):
                    return await handleDirectSystemCapability(capID: capID, arguments: args, rawUserInput: rawUserInput, genID: genID)

                default:
                    break
                }
            }

            let text = decision.conversationalResponse ?? "I can help you with desktop actions and autonomous tasks, sir."
            let rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: text, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .safe, route: .conversation, executor: .localConversation)
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )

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
                    let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .safe, route: .agenticTask, executor: .hermes)
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .continueTask,
                        action: .continueHandled,
                        snapshot: resumedSnapshot,
                        routingTrace: trace
                    )
                } else {
                    let rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: "I understand, but there's no pending task waiting for input right now, sir.", snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation, verification: "no_pending_task")
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot,
                        routingTrace: trace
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
                    let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation, verification: "ambiguous_referent")
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot,
                        routingTrace: trace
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
                        let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .lowRisk, route: .agenticTask, executor: .hermes)
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .startTask(query: goalText),
                            action: .taskStarted(taskID: snapshot.taskID),
                            snapshot: snapshot,
                            routingTrace: trace
                        )
                    case .confirm(_, let prompt):
                        let snapshot = await taskManager.requestConfirmation(request: goalText, prompt: prompt, generationID: genID)
                        let rogerResp = ResponseComposer.compose(
                            input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                            generationID: genID
                        )
                        let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .highRisk, route: .destructiveAction, executor: .policyGate, verification: "confirmation_required")
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .continueTask,
                            action: .continueHandled,
                            snapshot: snapshot,
                            routingTrace: trace
                        )
                    case .deny:
                        let rogerResp = ResponseComposer.compose(
                            input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                            generationID: genID
                        )
                        let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .critical, route: .destructiveAction, executor: .policyGate, verification: "denied")
                        return ConversationResponse(
                            rogerResponse: rogerResp,
                            intent: .unknown,
                            action: .noAction,
                            snapshot: taskManager.activeSnapshot,
                            routingTrace: trace
                        )
                    }
                case .unresolved:
                    let reply = decision.conversationalResponse ?? "I couldn't find what you're referring to, sir."
                    let rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: reply, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                    let trace = recordTrace(request: rawUserInput, intent: .contextualFollowUp, risk: .safe, route: .conversation, executor: .localConversation, verification: "unresolved_referent")
                    return ConversationResponse(
                        rogerResponse: rogerResp,
                        intent: .unknown,
                        action: .noAction,
                        snapshot: taskManager.activeSnapshot,
                        routingTrace: trace
                    )
                }
            }

        case .systemCapabilityCall:
            if let proposedAction = decision.proposedAction, case .systemCapability(let capID, let args) = proposedAction {
                return await handleDirectSystemCapability(capID: capID, arguments: args, rawUserInput: rawUserInput, genID: genID)
            } else {
                let result = await executeDirectActionFromText(rawUserInput)
                let rogerResp: RogerResponse
                if result.success {
                    rogerResp = ResponseComposer.compose(
                        input: .taskCompleted(resultText: result.resultText, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                } else {
                    let text = decision.conversationalResponse ?? result.resultText
                    rogerResp = ResponseComposer.compose(
                        input: .generalConversation(text: text, snapshot: taskManager.activeSnapshot),
                        generationID: genID
                    )
                }
                let trace = recordTrace(request: rawUserInput, intent: .systemCapabilityCall, risk: .safe, route: .directAction, executor: .directTool, verification: result.success ? "passed" : "failed")
                return ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .unknown,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }

        case .statusQuery:
            let snapshot = taskManager.activeSnapshot
            let rogerResp = ResponseComposer.compose(
                input: .status(snapshot: snapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .statusQuery, risk: .safe, route: .conversation, executor: .localConversation)
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .statusQuery,
                action: .statusAnswered,
                snapshot: snapshot,
                routingTrace: trace
            )

        case .cancellationRequest:
            if let snapshot = taskManager.activeSnapshot, snapshot.state.isActive {
                await taskManager.cancelActiveTask()
                let finalSnap = taskManager.activeSnapshot
                let rogerResp = ResponseComposer.compose(
                    input: .taskCancelled(snapshot: finalSnap),
                    generationID: genID
                )
                let trace = recordTrace(request: rawUserInput, intent: .cancellationRequest, risk: .safe, route: .conversation, executor: .localConversation)
                return ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .taskCancelled,
                    snapshot: finalSnap,
                    routingTrace: trace
                )
            } else {
                let rogerResp = ResponseComposer.compose(
                    input: .generalConversation(text: "There's nothing running right now, sir.", snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
                let trace = recordTrace(request: rawUserInput, intent: .cancellationRequest, risk: .safe, route: .conversation, executor: .localConversation)
                return ConversationResponse(
                    rogerResponse: rogerResp,
                    intent: .cancelTask,
                    action: .noAction,
                    snapshot: taskManager.activeSnapshot,
                    routingTrace: trace
                )
            }
        }
    }

    // MARK: - Parameter Validation & Pre-Execution Helpers

    public static func isFolderCreationMissingName(goal: String) -> Bool {
        let lower = goal.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let isFolderRequest = (lower.contains("folder") || lower.contains("directory")) &&
                              (lower.contains("create") || lower.contains("make") || lower.contains("add") || lower.contains("new"))

        guard isFolderRequest else { return false }

        let explicitNameKeywords = ["named ", "called ", "with name ", "with the name ", "name it "]
        if explicitNameKeywords.contains(where: { lower.contains($0) }) {
            return false
        }

        return true
    }

    private func createPreExecutionClarificationSession(request: String, prompt: String, generationID: UUID) async -> TaskSnapshot {
        if let current = taskManager.activeSession, current.state.isActive {
            await taskManager.cancelActiveTask()
        }
        let taskID = UUID()
        let session = TaskSession(
            taskID: taskID,
            generationID: generationID,
            hermesSessionID: nil,
            originalRequest: request,
            state: .waitingForClarification,
            startedAt: Date(),
            lastUpdatedAt: Date(),
            activitySummary: "Waiting for clarification...",
            clarificationPrompt: prompt
        )
        taskManager.setActiveSessionForTesting(session)
        return TaskSnapshot(session: session)
    }

    // MARK: - Visual Perception Helpers

    private func isVisualQuery(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("on my screen") || lower.contains("on the screen") || lower.contains("read my screen") || lower.contains("inspect screen") || lower.contains("check my screen") || lower.contains("what's on my screen") || lower.contains("what is on my screen") || lower.contains("describe my screen")
    }

    private func isVisualActionRequest(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("click ") || lower.hasPrefix("press ") ||
           lower.hasPrefix("tap ") || lower.hasPrefix("select ") ||
           lower.hasPrefix("double click ") || lower.hasPrefix("double-click ") ||
           lower.hasPrefix("right click ") || lower.hasPrefix("right-click ") ||
           lower.hasPrefix("type ") || lower.hasPrefix("enter text ") ||
           lower.contains(" button") || lower.contains(" icon") {
            return true
        }
        return false
    }

    private func handleVisualAction(requestText: String, rawUserInput: String, genID: UUID) async -> ConversationResponse {
        let req = VisualActionRequest.parse(from: requestText)
        let result = await visualActionExecutor.execute(request: req)

        let rogerResp: RogerResponse
        let verification: String

        if result.status == .success && result.verificationStatus == .passed {
            verification = "passed"
            rogerResp = ResponseComposer.compose(
                input: .taskCompleted(resultText: result.message, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
        } else if result.status == .ambiguous || result.verificationStatus == .ambiguous {
            verification = "ambiguous"
            rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: result.message, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
        } else if result.verificationStatus == .unverified {
            verification = "unverified"
            rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: result.message, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
        } else {
            verification = "failed"
            rogerResp = ResponseComposer.compose(
                input: .generalConversation(text: result.message, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
        }

        let trace = recordTrace(
            request: rawUserInput,
            intent: .executionTaskProposal,
            risk: result.status == .ambiguous ? .highRisk : (result.status == .success ? .safe : .lowRisk),
            route: .visualAction,
            executor: .perception,
            verification: verification,
            metrics: result.metrics
        )

        return ConversationResponse(
            rogerResponse: rogerResp,
            intent: .unknown,
            action: .noAction,
            snapshot: taskManager.activeSnapshot,
            routingTrace: trace
        )
    }

    private func handleVisualInspection(prompt: String, rawUserInput: String, genID: UUID) async -> ConversationResponse {
        let proposedAction = ActionProposal.visualInspection(prompt: prompt)
        let context = PolicyContext(userPrompt: rawUserInput)
        let policyDecision = ActionPolicy.evaluate(proposal: proposedAction, context: context)

        switch policyDecision {
        case .allow:
            let resultText = await executeVisualScreenAnalysis(prompt: prompt)
            let rogerResp = ResponseComposer.compose(
                input: .taskCompleted(resultText: resultText, snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .safe, route: .visualAction, executor: .perception, verification: "passed")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )
        case .confirm(_, let promptMsg):
            let snapshot = await taskManager.requestConfirmation(request: rawUserInput, prompt: promptMsg, generationID: genID)
            let rogerResp = ResponseComposer.compose(
                input: .confirmationPrompt(prompt: promptMsg, snapshot: snapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .highRisk, route: .confirmationRequired, executor: .policyGate, verification: "confirmation_required")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .continueTask,
                action: .continueHandled,
                snapshot: snapshot,
                routingTrace: trace
            )
        case .deny:
            let rogerResp = ResponseComposer.compose(
                input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .executionTaskProposal, risk: .critical, route: .visualAction, executor: .policyGate, verification: "denied")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )
        }
    }

    private func executeVisualScreenAnalysis(prompt: String) async -> String {
        let cgImage: CGImage
        do {
            cgImage = try await screenCaptureHandler()
        } catch {
            print("[Perception] ScreenCaptureKit capture error: \(error.localizedDescription)")
            return "I couldn't capture your screen, sir. Please verify Screen Recording permissions."
        }

        async let auxOCRTask = recognizeTextInImage(cgImage)
        let windowContexts = try? await getWindowContextsExcludingRoger()
        let auxOCRText = await auxOCRTask

        do {
            let semanticAnalysis = try await multimodalVisionGateway.analyze(
                image: cgImage,
                prompt: prompt,
                auxOCRText: auxOCRText,
                windowContexts: windowContexts
            )
            return semanticAnalysis
        } catch {
            print("[Perception] Multimodal vision analysis failed/unavailable: \(error.localizedDescription)")
            return "I can capture your screen, sir, but semantic visual analysis is currently unavailable."
        }
    }

    private func getWindowContextsExcludingRoger() async throws -> [WindowContext] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let rogerPID = ProcessInfo.processInfo.processIdentifier
        var contexts: [WindowContext] = []
        for window in content.windows {
            if let owner = window.owningApplication, owner.processID != rogerPID {
                contexts.append(WindowContext(
                    windowID: window.windowID,
                    title: window.title,
                    bounds: window.frame,
                    isMain: window.isOnScreen
                ))
            }
        }
        return contexts
    }

    private func captureScreenExcludingRoger() async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let rogerPID = ProcessInfo.processInfo.processIdentifier
        let rogerWindows = content.windows.filter { $0.owningApplication?.processID == rogerPID }

        let mainDisplayID = CGMainDisplayID()
        guard let targetDisplay = content.displays.first(where: { $0.displayID == mainDisplayID }) ?? content.displays.first else {
            throw NSError(domain: "ScreenCaptureKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "No active screen display available"])
        }

        let filter = SCContentFilter(display: targetDisplay, excludingWindows: rogerWindows)
        let config = SCStreamConfiguration()
        config.width = targetDisplay.width
        config.height = targetDisplay.height
        config.showsCursor = false

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func recognizeTextInImage(_ image: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                guard let observations = request.results as? [VNRecognizedTextObservation], error == nil else {
                    continuation.resume(returning: "")
                    return
                }
                let strings = observations.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: strings.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: "")
            }
        }
    }

    // MARK: - Direct Action Execution Helpers

    private func handleDirectSystemCapability(capID: SystemCapabilityID, arguments: [String: String], rawUserInput: String, genID: UUID) async -> ConversationResponse {
        let proposedAction = ActionProposal.systemCapability(capabilityID: capID, arguments: arguments)
        let context = PolicyContext(userPrompt: rawUserInput)
        let policyDecision = ActionPolicy.evaluate(proposal: proposedAction, context: context)

        switch policyDecision {
        case .allow:
            let (kind, target) = extractTargetAndKind(for: capID, arguments: arguments)
            let result = await DirectActionEngine.execute(kind: kind, target: target, arguments: arguments)
            let rogerResp: RogerResponse
            if result.success {
                rogerResp = ResponseComposer.compose(
                    input: .taskCompleted(resultText: result.resultText, snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
            } else {
                rogerResp = ResponseComposer.compose(
                    input: .taskFailed(errorText: result.resultText, snapshot: taskManager.activeSnapshot),
                    generationID: genID
                )
            }
            let trace = recordTrace(request: rawUserInput, intent: .systemCapabilityCall, risk: .safe, route: .directAction, executor: .directTool, verification: result.success ? "passed" : "failed")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .startTask(query: result.resultText),
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )

        case .confirm(_, let prompt):
            let snapshot = await taskManager.requestConfirmation(request: rawUserInput, prompt: prompt, generationID: genID)
            let rogerResp = ResponseComposer.compose(
                input: .confirmationPrompt(prompt: prompt, snapshot: snapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .systemCapabilityCall, risk: .highRisk, route: .confirmationRequired, executor: .policyGate, verification: "confirmation_required")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .continueTask,
                action: .continueHandled,
                snapshot: snapshot,
                routingTrace: trace
            )

        case .deny:
            let rogerResp = ResponseComposer.compose(
                input: .error(message: "I can't safely do that, sir.", snapshot: taskManager.activeSnapshot),
                generationID: genID
            )
            let trace = recordTrace(request: rawUserInput, intent: .systemCapabilityCall, risk: .critical, route: .directAction, executor: .policyGate, verification: "denied")
            return ConversationResponse(
                rogerResponse: rogerResp,
                intent: .unknown,
                action: .noAction,
                snapshot: taskManager.activeSnapshot,
                routingTrace: trace
            )
        }
    }

    private func extractTargetAndKind(for capID: SystemCapabilityID, arguments: [String: String]) -> (DirectActionKind, String) {
        switch capID {
        case .launchApplication:
            let appName = arguments["name"] ?? arguments["appName"] ?? arguments["application"] ?? arguments["target"] ?? ""
            if appName.hasPrefix("http://") || appName.hasPrefix("https://") {
                return (.openURL, appName)
            }
            return (.launchApplication, appName)
        case .setVolumeLevel:
            let level = arguments["level"] ?? arguments["volume"] ?? arguments["target"] ?? ""
            return (.setVolumeLevel, level)
        case .lockScreen:
            return (.lockScreen, "")
        case .captureScreen:
            return (.captureScreen, "")
        }
    }

    private func executeDirectActionFromText(_ input: String) async -> DirectActionResult {
        let lower = input.lowercased()
        if lower.contains("safari") || lower.hasPrefix("open ") {
            var app = "Safari"
            if let range = lower.range(of: "open ") {
                let sub = String(input[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !sub.isEmpty { app = sub }
            }
            return await DirectActionEngine.execute(kind: .launchApplication, target: app)
        } else if lower.contains("volume") {
            var level = "50"
            let digits = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            if !digits.isEmpty { level = digits }
            return await DirectActionEngine.execute(kind: .setVolumeLevel, target: level)
        } else if lower.contains("lock screen") || lower.contains("lock my screen") {
            return await DirectActionEngine.execute(kind: .lockScreen)
        } else if lower.contains("screenshot") || lower.contains("capture screen") {
            return await DirectActionEngine.execute(kind: .captureScreen)
        }
        return DirectActionResult(success: false, resultText: "Direct computer action will be available soon, sir.", kind: .launchApplication)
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
