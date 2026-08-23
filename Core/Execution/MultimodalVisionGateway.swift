import Foundation
import CoreGraphics
import AppKit

// MARK: - Multimodal Vision Gateway Protocol

public protocol MultimodalVisionGatewayProtocol: Sendable {
    func analyze(
        image: CGImage,
        prompt: String,
        auxOCRText: String?,
        windowContexts: [WindowContext]?
    ) async throws -> String
}

// MARK: - Concrete Default Gateway Implementation

public final class DefaultMultimodalVisionGateway: MultimodalVisionGatewayProtocol, @unchecked Sendable {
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

    public func analyze(
        image: CGImage,
        prompt: String,
        auxOCRText: String? = nil,
        windowContexts: [WindowContext]? = nil
    ) async throws -> String {
        guard let base64DataURL = Self.encodeCGImageToBase64DataURL(image) else {
            throw NSError(domain: "MultimodalVisionGateway", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode screen image to base64"])
        }

        let systemPrompt = """
        You are Roger's semantic visual-reasoning engine. Analyze the provided screenshot and answer the user's request.
        
        INSTRUCTIONS:
        1. Provide a clear, natural semantic summary of what is visibly present on screen.
        2. Identify major active applications and window titles when visually apparent.
        3. Describe key UI regions, active dialogs, alerts, graphics, or focused elements.
        4. Preserve meaningful spatial relationships (e.g. left sidebar, foreground window, background terminal).
        5. DO NOT dump raw OCR text lists or robotic bullet points.
        6. DO NOT hallucinate elements not visible in the screenshot.
        7. Be concise, direct, and conversational.
        8. Format the summary as a cohesive 2-4 sentence overview that flows naturally when read aloud.
        """

        var userMessageText = prompt
        if let windowContexts, !windowContexts.isEmpty {
            let titles = windowContexts.compactMap { $0.title }.filter { !$0.isEmpty }
            if !titles.isEmpty {
                userMessageText += "\n[Visible window titles: \(titles.joined(separator: ", "))]"
            }
        }
        if let auxOCRText, !auxOCRText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let snippet = auxOCRText.count > 200 ? String(auxOCRText.prefix(200)) + "..." : auxOCRText
            userMessageText += "\n[Auxiliary extracted text snippet: \(snippet)]"
        }

        let payloadContent: [[String: Any]] = [
            [
                "type": "text",
                "text": userMessageText
            ],
            [
                "type": "image_url",
                "image_url": [
                    "url": base64DataURL
                ]
            ]
        ]

        let messagesList: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": payloadContent]
        ]

        let payload: [String: Any] = [
            "model": modelName,
            "stream": false,
            "messages": messagesList,
            "temperature": 0.2
        ]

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
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: urlRequest)
        guard let httpRes = response as? HTTPURLResponse, httpRes.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "MultimodalVisionGateway", code: 2, userInfo: [NSLocalizedDescriptionKey: "Vision gateway request failed with HTTP \(code)"])
        }

        struct LLMVisionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let decoded = try JSONDecoder().decode(LLMVisionResponse.self, from: data)
        guard let rawContent = decoded.choices.first?.message.content else {
            throw NSError(domain: "MultimodalVisionGateway", code: 3, userInfo: [NSLocalizedDescriptionKey: "Empty or invalid response content from vision gateway"])
        }

        let cleaned = cleanMarkdownFences(rawContent).trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            throw NSError(domain: "MultimodalVisionGateway", code: 4, userInfo: [NSLocalizedDescriptionKey: "Vision reasoning returned empty response"])
        }

        return cleaned
    }

    private static func encodeCGImageToBase64DataURL(_ cgImage: CGImage) -> String? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            return nil
        }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }

    private func cleanMarkdownFences(_ text: String) -> String {
        var clean = text
        if clean.hasPrefix("```") {
            let lines = clean.components(separatedBy: .newlines)
            if lines.count >= 2 {
                clean = lines.dropFirst().joined(separator: "\n")
            }
            if clean.hasSuffix("```") {
                clean = String(clean.dropLast(3))
            }
        }
        return clean.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func resolveBaseURL(overrideURL: URL?) -> URL {
        if let overrideURL { return normalizeURL(overrideURL) }
        let env = ProcessInfo.processInfo.environment
        if let envURLString = env["OMNIROUTE_BASE_URL"] ?? env["OMNIROUTE_URL"], !envURLString.isEmpty, let envURL = URL(string: envURLString) {
            return normalizeURL(envURL)
        }
        return URL(string: "http://127.0.0.1:20128/v1/chat/completions")!
    }

    private static func resolveModelName(overrideModel: String?) -> String {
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

    private static func resolveAPIKey(overrideKey: String?) -> String? {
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

// MARK: - Mock Multimodal Vision Gateway for Deterministic Testing

public final class MockMultimodalVisionGateway: MultimodalVisionGatewayProtocol, @unchecked Sendable {
    public var mockHandler: ((CGImage, String, String?, [WindowContext]?) async throws -> String)?
    public private(set) var recordedPrompts: [String] = []
    public private(set) var recordedImages: [CGImage] = []
    public private(set) var recordedAuxText: [String?] = []
    public var shouldFail: Bool = false
    public var mockResult: String = "You're currently viewing ChatGPT with a navigation sidebar on the left and a Terminal window behind it."

    public init(handler: ((CGImage, String, String?, [WindowContext]?) async throws -> String)? = nil) {
        self.mockHandler = handler
    }

    public func analyze(
        image: CGImage,
        prompt: String,
        auxOCRText: String? = nil,
        windowContexts: [WindowContext]? = nil
    ) async throws -> String {
        recordedImages.append(image)
        recordedPrompts.append(prompt)
        recordedAuxText.append(auxOCRText)

        if shouldFail {
            throw NSError(domain: "MockMultimodalVisionGateway", code: 500, userInfo: [NSLocalizedDescriptionKey: "Mock vision analysis intentional failure"])
        }

        if let mockHandler {
            return try await mockHandler(image, prompt, auxOCRText, windowContexts)
        }

        return mockResult
    }
}
