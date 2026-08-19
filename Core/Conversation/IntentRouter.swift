import Foundation

/// Deterministic classifier routing raw user utterances to conversation intents without external LLM calls.
public enum IntentRouter {
    /// Classify a raw user utterance into a ConversationIntent.
    public static func classify(_ utterance: String) -> ConversationIntent {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .unknown
        }

        let lower = trimmed.lowercased()

        // 1. Cancellation patterns (exact keyword matches for conservative routing)
        if isCancellation(lower) {
            return .cancelTask
        }

        // 2. Status query patterns
        if isStatusQuery(lower) {
            return .statusQuery
        }

        // 3. Continue patterns
        if isContinueQuery(lower) {
            return .continueTask
        }

        // 4. Default: New Task
        return .startTask(query: trimmed)
    }

    private static func isCancellation(_ text: String) -> Bool {
        let cancelKeywords = [
            "stop",
            "cancel",
            "stop working",
            "cancel that",
            "never mind",
            "emergency stop"
        ]
        return cancelKeywords.contains(text)
    }

    private static func isStatusQuery(_ text: String) -> Bool {
        let statusKeywords = [
            "what's the status?",
            "what's the status",
            "what is the status?",
            "what is the status",
            "how's that going?",
            "how's that going",
            "how is it going?",
            "how is it going",
            "how's it going?",
            "how's it going",
            "are you still working?",
            "are you still working",
            "what are you doing?",
            "what are you doing",
            "status"
        ]
        return statusKeywords.contains(text)
    }

    private static func isContinueQuery(_ text: String) -> Bool {
        let continueKeywords = [
            "continue",
            "keep going",
            "carry on"
        ]
        return continueKeywords.contains(text)
    }
}
