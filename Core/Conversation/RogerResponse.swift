import Foundation

/// Classification of Roger's composed output for UI and Speech systems.
public enum ResponseType: String, Equatable, Sendable, Codable {
    case acknowledgement
    case conversational
    case taskStarted
    case taskCompleted
    case taskFailed
    case taskCancelled
    case status
    case clarification
    case confirmation
    case permission
    case error
    case degradedService
    case contextualClarification
}

/// Unified, structured output representation produced by `ResponseComposer` for Roger's UI and SpeechOutputService.
public struct RogerResponse: Equatable, Sendable {
    /// Spoken text to be synthesized by SpeechOutputService.
    public let spokenText: String

    /// Display text to be presented in the user interface.
    public let displayText: String

    /// Output semantics classification.
    public let responseType: ResponseType

    /// Flag indicating if this response should be spoken via TTS.
    public let shouldSpeak: Bool

    /// Flag indicating if this response should be displayed in UI.
    public let shouldDisplay: Bool

    /// Optional follow-up context or snapshot carrying referents / active task state.
    public let followUpContext: TaskSnapshot?

    /// Voice / request generation identifier protecting against stale asynchronous callbacks.
    public let generationID: UUID

    public init(
        spokenText: String,
        displayText: String,
        responseType: ResponseType,
        shouldSpeak: Bool = true,
        shouldDisplay: Bool = true,
        followUpContext: TaskSnapshot? = nil,
        generationID: UUID = UUID()
    ) {
        self.spokenText = spokenText
        self.displayText = displayText
        self.responseType = responseType
        self.shouldSpeak = shouldSpeak
        self.shouldDisplay = shouldDisplay
        self.followUpContext = followUpContext
        self.generationID = generationID
    }
}
