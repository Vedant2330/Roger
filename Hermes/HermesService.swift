import Foundation

/// High-level service coordinating UI requests with the Hermes transport layer.
@Observable
@MainActor
public final class HermesService {
    public let transport: HermesTransport
    public private(set) var isAvailable = false
    public private(set) var isProcessing = false
    public private(set) var currentSessionId: String?

    private var activeTask: Task<HermesResponse, Error>?
    private var currentGenerationId = UUID()

    public init(transport: HermesTransport = HermesCLITransport()) {
        self.transport = transport
    }

    public func checkAvailability() async {
        isAvailable = await transport.checkAvailability()
    }

    @discardableResult
    public func sendRequest(_ query: String) async throws -> HermesResponse {
        cancelActiveTaskInternal()

        let generation = UUID()
        currentGenerationId = generation
        isProcessing = true

        let task = Task<HermesResponse, Error> {
            try await transport.sendRequest(query, sessionId: currentSessionId)
        }
        activeTask = task

        defer {
            if currentGenerationId == generation {
                isProcessing = false
                activeTask = nil
            }
        }

        let response = try await task.value

        guard currentGenerationId == generation else {
            throw HermesTransportError.cancelled
        }

        if response.isSuccess, let id = response.sessionId {
            currentSessionId = id
        }

        return response
    }

    /// Stream lifecycle events for a Hermes request asynchronously.
    public func streamRequest(_ query: String, taskID: UUID? = nil) -> AsyncStream<HermesTransportEvent> {
        cancelActiveTaskInternal()

        let generation = UUID()
        currentGenerationId = generation
        isProcessing = true

        let stream = transport.streamRequest(query, sessionId: currentSessionId, taskID: taskID)

        return AsyncStream { continuation in
            Task {
                for await event in stream {
                    guard currentGenerationId == generation else {
                        continuation.yield(.cancelled)
                        break
                    }

                    switch event {
                    case .sessionIdDiscovered(let id):
                        currentSessionId = id
                    case .completed(let response):
                        if let id = response.sessionId {
                            currentSessionId = id
                        }
                        isProcessing = false
                    case .cancelled, .failed:
                        isProcessing = false
                    default:
                        break
                    }

                    continuation.yield(event)
                }
                continuation.finish()
            }
        }
    }

    /// Cancel the current in-flight request and stop owned Hermes processes.
    public func cancelCurrentRequest() async {
        cancelActiveTaskInternal()
        await transport.cancelCurrentRequest()
    }

    public func clearSession() {
        currentSessionId = nil
    }

    private func cancelActiveTaskInternal() {
        currentGenerationId = UUID()
        activeTask?.cancel()
        activeTask = nil
        isProcessing = false
    }
}
