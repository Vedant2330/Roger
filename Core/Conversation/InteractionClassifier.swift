import Foundation

/// Classification of Hermes text outputs to detect interaction waiting states and execution warnings.
public enum InteractionType: Equatable, Sendable {
    case normalResult
    case completedWithWarning(warning: String, resultText: String)
    case clarificationRequested(prompt: String)
    case confirmationRequested(prompt: String)
    case permissionRequired(description: String)
}

/// Conservative classifier evaluating Hermes text output for waiting states and warnings without LLM dependencies.
public enum InteractionClassifier {
    public static func classify(_ text: String) -> InteractionType {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .normalResult
        }

        let cleaned = cleanTimeoutText(trimmed)
        let cleanedLower = cleaned.lowercased()
        let originalLower = trimmed.lowercased()

        // 1. Permission checks (OS permission restrictions / denials)
        if isPermissionRequirement(cleanedLower) || isPermissionRequirement(originalLower) {
            let desc = cleaned.isEmpty ? trimmed : cleaned
            return .permissionRequired(description: desc)
        }

        // 2. Clarification checks (requests for missing information)
        if isClarificationRequest(cleanedLower) {
            return .clarificationRequested(prompt: cleaned)
        }

        // 3. Confirmation checks (requests for explicit user approval before actions)
        if isConfirmationRequest(cleanedLower) {
            return .confirmationRequested(prompt: cleaned)
        }

        // 4. Timeout / Degraded execution warning check
        // Only classify as timeout warning if there is NO usable result or the remaining non-annotation text is an actual timeout failure message.
        if cleaned.isEmpty && isTimeoutWarning(originalLower) {
            return .completedWithWarning(warning: "Completed with a timeout", resultText: trimmed)
        }
        if isTimeoutWarning(cleanedLower) {
            return .completedWithWarning(warning: "Completed with a timeout", resultText: cleaned)
        }

        return .normalResult
    }

    private static func isTimeoutWarning(_ lower: String) -> Bool {
        let timeoutTriggers = [
            "timed out",
            "clarify timed out",
            "confirmation timed out",
            "request timed out",
            "operation timed out"
        ]
        return timeoutTriggers.contains { lower.contains($0) }
    }

    /// Strips technical parenthetical timeout annotations like "(clarify timed out after 120s — agent will decide)".
    public static func cleanTimeoutText(_ text: String) -> String {
        var cleaned = text
        if let regex = try? NSRegularExpression(pattern: "\\([^)]*timed?\\s*out[^)]*\\)|\\([^)]*timeout[^)]*\\)", options: [.caseInsensitive]) {
            let range = NSRange(location: 0, length: cleaned.utf16.count)
            cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
        }
        // Also strip leading "Done, sir." if present in raw output
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isPermissionRequirement(_ lower: String) -> Bool {
        let permissionKeywords = [
            "operation not permitted",
            "permission denied",
            "access denied",
            "requires full disk access",
            "permission required",
            "permission is required",
            "requires permission",
            "need permission",
            "needs permission",
            "requires accessibility permission",
            "requires automation permission"
        ]
        return permissionKeywords.contains { lower.contains($0) }
    }

    private static func isConfirmationRequest(_ lower: String) -> Bool {
        let confirmationTriggers = [
            "should i delete",
            "do you want me to delete",
            "do you want me to remove",
            "should i remove",
            "should i proceed",
            "do you want me to proceed",
            "do you want me to continue",
            "would you like me to proceed",
            "would you like me to delete",
            "would you like me to remove",
            "should i move",
            "do you want me to move",
            "would you like me to move",
            "do you confirm",
            "please confirm",
            "are you sure you want to delete",
            "are you sure you want me to"
        ]
        if confirmationTriggers.contains(where: { lower.contains($0) }) {
            return true
        }

        if lower.contains("?") {
            if lower.contains("should i ") || lower.contains("do you want me to ") || lower.contains("would you like me to ") {
                return true
            }
        }

        return false
    }

    private static func isClarificationRequest(_ lower: String) -> Bool {
        guard lower.contains("?") else { return false }

        let clarificationTriggers = [
            "which folder",
            "which directory",
            "which file",
            "what name",
            "where should",
            "which project",
            "could you specify",
            "please specify",
            "which one",
            "which of these",
            "do you want to use the existing folder or",
            "what would you like to name",
            "what name would you like",
            "what should i name",
            "what would you like me to call",
            "which name would you like",
            "what should i call",
            "please provide a name",
            "what name should i use",
            "what to name"
        ]
        return clarificationTriggers.contains { lower.contains($0) }
    }
}
