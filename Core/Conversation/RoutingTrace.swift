import Foundation

/// Architectural classification of user request routing in OmniRouter.
public enum RoutingCategory: String, Codable, Equatable, Sendable {
    case conversation
    case directAction
    case agenticTask
    case visualAction
    case destructiveAction
    case confirmationRequired
}

/// System executor selected for a given route.
public enum RoutingExecutor: String, Codable, Equatable, Sendable {
    case localConversation
    case directTool
    case hermes
    case perception
    case policyGate
}

/// Sanitized performance and execution metrics for Phase III-D perception and action timing.
public struct PhaseIIIDMetrics: Codable, Equatable, Sendable {
    public let prePerceptionLatency: Double
    public let targetResolutionLatency: Double
    public let actionLatency: Double
    public let postPerceptionLatency: Double
    public let verificationLatency: Double
    public let retryCount: Int

    public init(
        prePerceptionLatency: Double = 0.0,
        targetResolutionLatency: Double = 0.0,
        actionLatency: Double = 0.0,
        postPerceptionLatency: Double = 0.0,
        verificationLatency: Double = 0.0,
        retryCount: Int = 0
    ) {
        self.prePerceptionLatency = prePerceptionLatency
        self.targetResolutionLatency = targetResolutionLatency
        self.actionLatency = actionLatency
        self.postPerceptionLatency = postPerceptionLatency
        self.verificationLatency = verificationLatency
        self.retryCount = retryCount
    }
}

/// Transparent observability trace for testing, debugging, and auditing conversational routing decisions.
public struct RoutingTrace: Codable, Equatable, Sendable {
    public let request: String
    public let intent: SystemIntentCategory
    public let risk: ActionRisk
    public let route: RoutingCategory
    public let executor: RoutingExecutor
    public let verification: String
    public let timestamp: Date
    public let metrics: PhaseIIIDMetrics?

    public init(
        request: String,
        intent: SystemIntentCategory,
        risk: ActionRisk,
        route: RoutingCategory,
        executor: RoutingExecutor,
        verification: String = "passed",
        timestamp: Date = Date(),
        metrics: PhaseIIIDMetrics? = nil
    ) {
        self.request = request
        self.intent = intent
        self.risk = risk
        self.route = route
        self.executor = executor
        self.verification = verification
        self.timestamp = timestamp
        self.metrics = metrics
    }
}
