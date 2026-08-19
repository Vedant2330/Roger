import Foundation

// MARK: - Transport Event

/// Observable lifecycle events emitted by Hermes process execution.
public enum HermesTransportEvent: Sendable, Equatable {
    /// Process launched with PID.
    case processStarted(pid: Int32)

    /// Standard error output chunk received.
    case stderrReceived(text: String)

    /// Session ID extracted from stderr (session_id: <id>).
    case sessionIdDiscovered(sessionId: String)

    /// Standard output text response captured upon turn completion.
    case stdoutReceived(text: String)

    /// Process terminated with exit code.
    case processExited(exitCode: Int32)

    /// Request completed successfully with final response.
    case completed(response: HermesResponse)

    /// Request cancelled by user or process termination.
    case cancelled

    /// Request failed with an error description.
    case failed(error: String)
}

// MARK: - Transport Response

public struct HermesResponse: Sendable, Equatable {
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
        exitCode == 143 || exitCode == 130 || exitCode == 137 || error == "Request cancelled"
    }
}

// MARK: - Transport Protocol

public protocol HermesTransport: Sendable {
    func sendRequest(_ query: String, sessionId: String?) async throws -> HermesResponse
    func streamRequest(_ query: String, sessionId: String?, taskID: UUID?) -> AsyncStream<HermesTransportEvent>
    func cancelCurrentRequest() async
    func checkAvailability() async -> Bool
}

// MARK: - Transport Errors

public enum HermesTransportError: Error, LocalizedError, Equatable {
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
