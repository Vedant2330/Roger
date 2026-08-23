import Foundation

// MARK: - Request & Data Contracts

public struct TurnHistoryItem: Codable, Equatable, Sendable {
    public let role: String
    public let text: String
    public let timestamp: Date
    public let generationID: UUID?

    public init(role: String, text: String, timestamp: Date = Date(), generationID: UUID? = nil) {
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.generationID = generationID
    }
}

public struct ActiveTaskSummary: Codable, Equatable, Sendable {
    public let taskID: UUID
    public let state: String
    public let goal: String?

    public init(taskID: UUID, state: String, goal: String? = nil) {
        self.taskID = taskID
        self.state = state
        self.goal = goal
    }
}

public struct PendingInteractionState: Codable, Equatable, Sendable {
    public let kind: String
    public let prompt: String?

    public init(kind: String, prompt: String? = nil) {
        self.kind = kind
        self.prompt = prompt
    }
}

public struct CapabilityDescription: Codable, Equatable, Sendable {
    public let id: String
    public let description: String

    public init(id: String, description: String) {
        self.id = id
        self.description = description
    }
}

public struct SecurityConstraints: Codable, Equatable, Sendable {
    public let allowedActionTypes: [String]

    public init(allowedActionTypes: [String] = ["dialogue", "taskExecution", "resolvePendingInteraction", "systemCapability", "visualInspection"]) {
        self.allowedActionTypes = allowedActionTypes
    }
}

public struct ConversationRequest: Equatable, Sendable {
    public let conversationID: UUID
    public let generationID: UUID
    public let userInput: String
    public let dialogHistory: [TurnHistoryItem]
    public let activeTaskSummary: ActiveTaskSummary?
    public let pendingInteractionState: PendingInteractionState?
    public let availableCapabilities: [CapabilityDescription]
    public let availableReferents: [ReferentSummary]
    public let policyConstraints: SecurityConstraints

    public init(
        conversationID: UUID = UUID(),
        generationID: UUID = UUID(),
        userInput: String,
        dialogHistory: [TurnHistoryItem] = [],
        activeTaskSummary: ActiveTaskSummary? = nil,
        pendingInteractionState: PendingInteractionState? = nil,
        availableCapabilities: [CapabilityDescription] = [],
        availableReferents: [ReferentSummary] = [],
        policyConstraints: SecurityConstraints = SecurityConstraints()
    ) {
        self.conversationID = conversationID
        self.generationID = generationID
        self.userInput = userInput
        self.dialogHistory = dialogHistory
        self.activeTaskSummary = activeTaskSummary
        self.pendingInteractionState = pendingInteractionState
        self.availableCapabilities = availableCapabilities
        self.availableReferents = availableReferents
        self.policyConstraints = policyConstraints
    }
}

// MARK: - Enums & Decision Contracts

public enum SystemIntentCategory: String, Codable, Sendable {
    case socialDialogue
    case generalKnowledge
    case executionTaskProposal
    case systemCapabilityCall
    case contextualFollowUp
    case statusQuery
    case cancellationRequest
    case ambiguousQuery
}

public enum SystemCapabilityID: String, Codable, Sendable {
    case launchApplication
    case setVolumeLevel
    case lockScreen
    case captureScreen
}

public enum ActionProposal: Equatable, Codable, Sendable {
    case taskExecution(goal: String)
    case resolvePendingInteraction(userInput: String)
    case systemCapability(capabilityID: SystemCapabilityID, arguments: [String: String])
    case visualInspection(prompt: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case goal
        case userInput
        case capabilityID
        case arguments
        case prompt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "taskExecution":
            let goal = try container.decode(String.self, forKey: .goal)
            self = .taskExecution(goal: goal)
        case "resolvePendingInteraction":
            let userInput = try container.decode(String.self, forKey: .userInput)
            self = .resolvePendingInteraction(userInput: userInput)
        case "systemCapability":
            let capID = try container.decode(SystemCapabilityID.self, forKey: .capabilityID)
            let args = try container.decodeIfPresent([String: String].self, forKey: .arguments) ?? [:]
            self = .systemCapability(capabilityID: capID, arguments: args)
        case "visualInspection":
            let prompt = try container.decode(String.self, forKey: .prompt)
            self = .visualInspection(prompt: prompt)
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown ActionProposal type: \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .taskExecution(let goal):
            try container.encode("taskExecution", forKey: .type)
            try container.encode(goal, forKey: .goal)
        case .resolvePendingInteraction(let userInput):
            try container.encode("resolvePendingInteraction", forKey: .type)
            try container.encode(userInput, forKey: .userInput)
        case .systemCapability(let capID, let args):
            try container.encode("systemCapability", forKey: .type)
            try container.encode(capID, forKey: .capabilityID)
            try container.encode(args, forKey: .arguments)
        case .visualInspection(let prompt):
            try container.encode("visualInspection", forKey: .type)
            try container.encode(prompt, forKey: .prompt)
        }
    }
}

public struct ConversationDecision: Equatable, Codable, Sendable {
    public let intent: SystemIntentCategory
    public let conversationalResponse: String?
    public let proposedAction: ActionProposal?
    public let confidence: Float
    public let referencedEntities: [String: String]
    public let requiresConfirmation: Bool

    public init(
        intent: SystemIntentCategory,
        conversationalResponse: String?,
        proposedAction: ActionProposal?,
        confidence: Float = 1.0,
        referencedEntities: [String: String] = [:],
        requiresConfirmation: Bool = false
    ) {
        self.intent = intent
        self.conversationalResponse = conversationalResponse
        self.proposedAction = proposedAction
        self.confidence = confidence
        self.referencedEntities = referencedEntities
        self.requiresConfirmation = requiresConfirmation
    }
}

// MARK: - Protocol & Abstraction

public protocol OmniRouteGateway: Sendable {
    func resolve(_ request: ConversationRequest) async throws -> ConversationDecision
}

// MARK: - Concrete Default Gateway Implementation

public final class DefaultOmniRouteGateway: OmniRouteGateway, @unchecked Sendable {
    public let apiURL: URL
    public let apiKey: String?
    public let modelName: String
    public let timeoutInterval: TimeInterval

    public init(
        apiURL: URL? = nil,
        apiKey: String? = nil,
        modelName: String? = nil,
        timeoutInterval: TimeInterval = 20.0
    ) {
        self.apiURL = Self.resolveBaseURL(overrideURL: apiURL)
        self.apiKey = Self.resolveAPIKey(overrideKey: apiKey)
        self.modelName = Self.resolveModelName(overrideModel: modelName)
        self.timeoutInterval = timeoutInterval
    }

    public func resolve(_ request: ConversationRequest) async throws -> ConversationDecision {
        do {
            return try await performLLMRequest(request)
        } catch {
            print("[OmniRoute] Request failed: \(error.localizedDescription)")
            throw error
        }
    }

    private func performLLMRequest(_ request: ConversationRequest) async throws -> ConversationDecision {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = timeoutInterval
        let session = URLSession(configuration: config)

        var urlRequest = URLRequest(url: apiURL)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        urlRequest.timeoutInterval = timeoutInterval

        let systemPrompt = """
        You are OmniRoute, the semantic understanding and decision gateway for Roger, a voice-first macOS assistant.
        Analyze the user's input and active state, then produce a JSON response matching this schema:
        {
          "intent": "<socialDialogue | generalKnowledge | executionTaskProposal | systemCapabilityCall | contextualFollowUp | statusQuery | cancellationRequest | ambiguousQuery>",
          "conversationalResponse": "<natural first-person response string for Roger to speak to user>",
          "proposedAction": <null OR ActionProposal object>,
          "confidence": <float 0.0 to 1.0>,
          "referencedEntities": {},
          "requiresConfirmation": false
        }

        ActionProposal formats:
        - Task execution: {"type": "taskExecution", "goal": "<high level goal string>"}
        - Resume pending interaction: {"type": "resolvePendingInteraction", "userInput": "<user input>"}
        - System capability: {"type": "systemCapability", "capabilityID": "<launchApplication|setVolumeLevel|lockScreen|captureScreen>", "arguments": {}}
        - Visual inspection: {"type": "visualInspection", "prompt": "<prompt>"}

        RULES:
        1. Greetings, social dialogue, chit-chat -> intent: "socialDialogue", proposedAction: null.
        2. Questions, technical queries ("Why PostgreSQL?", "Explain Docker") -> intent: "generalKnowledge", proposedAction: null.
        3. Action requests ("Create a folder on my desktop", "Organize my screenshots") -> intent: "executionTaskProposal", proposedAction: {"type": "taskExecution", "goal": "..."}.
        4. Referent follow-ups ("Delete it now", "Fix that") -> intent: "contextualFollowUp", proposedAction: null (unless resolving pending interaction).
        5. Screen inspection / visual queries ("What's on my screen?", "Read my screen", "Inspect screen") -> intent: "executionTaskProposal", proposedAction: {"type": "visualInspection", "prompt": "..."}.
        6. NEVER generate taskID, sessionID, generationID, process handles, or shell commands.
        """

        var messagesList: [[String: String]] = [
            ["role": "system", "content": systemPrompt]
        ]
        for turn in request.dialogHistory {
            messagesList.append(["role": turn.role, "content": turn.text])
        }

        var currentUserInput = request.userInput
        if !request.availableReferents.isEmpty {
            let referentsText = request.availableReferents.map { "\($0.displayName) (\($0.type.rawValue))" }.joined(separator: ", ")
            currentUserInput += "\n[Available referents: \(referentsText)]"
        }
        messagesList.append(["role": "user", "content": currentUserInput])

        let payload: [String: Any] = [
            "model": modelName,
            "stream": false,
            "response_format": ["type": "json_object"],
            "messages": messagesList,
            "temperature": 0.1
        ]

        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: urlRequest)
        guard let httpRes = response as? HTTPURLResponse, httpRes.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "OmniRouteGateway", code: 1, userInfo: [NSLocalizedDescriptionKey: "OmniRoute request failed with HTTP \(code)"])
        }

        struct LLMResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let decodedLLM = try JSONDecoder().decode(LLMResponse.self, from: data)
        guard let content = decodedLLM.choices.first?.message.content else {
            throw NSError(domain: "OmniRouteGateway", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid OmniRoute LLM payload"])
        }

        let cleanedJSON = Self.cleanJSONContent(content)
        guard let contentData = cleanedJSON.data(using: .utf8) else {
            throw NSError(domain: "OmniRouteGateway", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to process OmniRoute JSON bytes"])
        }

        return try JSONDecoder().decode(ConversationDecision.self, from: contentData)
    }

    private static func cleanJSONContent(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```json") {
            text = String(text.dropFirst(7))
        } else if text.hasPrefix("```") {
            text = String(text.dropFirst(3))
        }
        if text.hasSuffix("```") {
            text = String(text.dropLast(3))
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Configuration Resolution Helpers

    public static func resolveBaseURL(overrideURL: URL? = nil) -> URL {
        if let overrideURL { return normalizeURL(overrideURL) }
        let env = ProcessInfo.processInfo.environment
        if let envURLString = env["OMNIROUTE_BASE_URL"] ?? env["OMNIROUTE_URL"], !envURLString.isEmpty, let envURL = URL(string: envURLString) {
            return normalizeURL(envURL)
        }
        return URL(string: "http://127.0.0.1:20128/v1/chat/completions")!
    }

    public static func resolveModelName(overrideModel: String? = nil) -> String {
        if let overrideModel, !overrideModel.isEmpty { return overrideModel }
        if let envModel = ProcessInfo.processInfo.environment["OMNIROUTE_MODEL"], !envModel.isEmpty {
            return envModel
        }
        return "auto/claude-opus"
    }

    private static func normalizeURL(_ url: URL) -> URL {
        var str = url.absoluteString
        if str.hasSuffix("/") {
            str = String(str.dropLast())
        }
        if !str.hasSuffix("/chat/completions") {
            str += "/chat/completions"
        }
        return URL(string: str) ?? url
    }

    private static func resolveAPIKey(overrideKey: String? = nil) -> String? {
        if let overrideKey, !overrideKey.isEmpty { return overrideKey }
        let env = ProcessInfo.processInfo.environment
        if let envKey = env["OMNIROUTE_API_KEY"] ?? env["OPENROUTER_API_KEY"] ?? env["OPENAI_API_KEY"], !envKey.isEmpty {
            return envKey
        }
        return readDotEnvValue(key: "OMNIROUTE_API_KEY") ?? readDotEnvValue(key: "OPENROUTER_API_KEY")
    }

    private static func readDotEnvValue(key: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let envPath = home.appendingPathComponent(".hermes/.env").path
        guard let content = try? String(contentsOfFile: envPath, encoding: .utf8) else { return nil }
        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { continue }
            let parts = trimmed.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == 2 && parts[0] == key {
                return parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"\'"))
            }
        }
        return nil
    }
}

// MARK: - Mock Gateway for Testing

public final class MockOmniRouteGateway: OmniRouteGateway, @unchecked Sendable {
    public var mockHandler: ((ConversationRequest) async throws -> ConversationDecision)?
    public private(set) var recordedRequests: [ConversationRequest] = []

    public init(handler: ((ConversationRequest) async throws -> ConversationDecision)? = nil) {
        self.mockHandler = handler
    }

    public func resolve(_ request: ConversationRequest) async throws -> ConversationDecision {
        recordedRequests.append(request)
        if let mockHandler {
            return try await mockHandler(request)
        }
        return ConversationDecision(
            intent: .socialDialogue,
            conversationalResponse: "Mock response",
            proposedAction: nil
        )
    }
}
