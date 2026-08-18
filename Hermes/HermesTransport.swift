import Foundation

// MARK: - Transport Response

public struct HermesResponse: Sendable {
    public let text: String
    public let sessionId: String?
    public let exitCode: Int32
    public let error: String?

    public init(text: String, sessionId: String?, exitCode: Int32, error: String?) {
        self.text = text
        self.sessionId = sessionId
        self.exitCode = exitCode
        self.error = error
    }

    public var isSuccess: Bool {
        exitCode == 0 && error == nil
    }

    public var isCancelled: Bool {
        exitCode == 143 || exitCode == 130 || error == "Request cancelled"
    }
}

// MARK: - Transport Protocol

public protocol HermesTransport: Sendable {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse
    func cancelCurrentRequest() async
    func checkAvailability() async -> Bool
}

// MARK: - Transport Errors

public enum HermesTransportError: Error, LocalizedError {
    case executableNotFound
    case processFailed(String)
    case cancelled
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound:
            "Hermes executable not found"
        case .processFailed(let reason):
            "Hermes process failed: \(reason)"
        case .cancelled:
            "Hermes request was cancelled"
        case .invalidResponse(let reason):
            "Invalid response from Hermes: \(reason)"
        }
    }
}
