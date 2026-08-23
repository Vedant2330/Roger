import Foundation

/// Primary classification hints for decomposed intent items.
public enum CategoryHint: String, Codable, Sendable, Equatable {
    case conversational
    case directAction
    case visualAction
    case agenticTask
}

/// Atomic representation of a single top-level user intent within a turn.
public struct IntentItem: Equatable, Sendable {
    public let id: UUID
    public let rawText: String
    public let categoryHint: CategoryHint
    public let dependsOnIntentID: UUID?

    public init(
        id: UUID = UUID(),
        rawText: String,
        categoryHint: CategoryHint,
        dependsOnIntentID: UUID? = nil
    ) {
        self.id = id
        self.rawText = rawText
        self.categoryHint = categoryHint
        self.dependsOnIntentID = dependsOnIntentID
    }
}

/// Structural plan representing a user turn decomposed into intent items.
public struct TurnPlan: Equatable, Sendable {
    public let turnID: UUID
    public let originalUtterance: String
    public let intents: [IntentItem]
    public let isCompound: Bool

    public init(
        turnID: UUID = UUID(),
        originalUtterance: String,
        intents: [IntentItem],
        isCompound: Bool
    ) {
        self.turnID = turnID
        self.originalUtterance = originalUtterance
        self.intents = intents
        self.isCompound = isCompound
    }
}

/// Authoritative structural turn planner for Roger.
/// Decomposes raw user utterances into structural TurnPlans without executing actions or invoking LLMs.
public final class TurnPlanner: Sendable {
    public init() {}

    /// Decomposes a raw user turn utterance into a structural TurnPlan.
    public func planTurn(_ text: String, turnID: UUID = UUID()) -> TurnPlan {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let singleIntent = IntentItem(rawText: "", categoryHint: .conversational)
            return TurnPlan(turnID: turnID, originalUtterance: text, intents: [singleIntent], isCompound: false)
        }

        // 1. Check if the turn is compound
        if let rawSegments = detectCompoundSegments(trimmed), rawSegments.count > 1 {
            var items: [IntentItem] = []
            var previousID: UUID? = nil

            for (index, seg) in rawSegments.enumerated() {
                let hint = categorizeSegment(seg)
                let itemID = UUID()
                
                // Determine if this segment depends on previous
                let isDependent = (index > 0 && isDependentSegment(seg, previousCategory: items.last?.categoryHint))
                let depID = isDependent ? previousID : nil

                let item = IntentItem(
                    id: itemID,
                    rawText: seg,
                    categoryHint: hint,
                    dependsOnIntentID: depID
                )
                items.append(item)
                previousID = itemID
            }

            return TurnPlan(turnID: turnID, originalUtterance: trimmed, intents: items, isCompound: true)
        } else {
            // Single-intent turn fast path
            let hint = categorizeSegment(trimmed)
            let item = IntentItem(rawText: trimmed, categoryHint: hint)
            return TurnPlan(turnID: turnID, originalUtterance: trimmed, intents: [item], isCompound: false)
        }
    }

    // MARK: - Classification Helpers

    public func categorizeSegment(_ text: String) -> CategoryHint {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        if isVisualQuery(lower) {
            return .visualAction
        }
        if isDirectAction(lower) {
            return .directAction
        }
        if isConversationalOrCapabilityQuery(lower) {
            return .conversational
        }

        return .agenticTask
    }

    private func isConversationalOrCapabilityQuery(_ lower: String) -> Bool {
        let conversationalPhrases = [
            "what can you do",
            "what are your capabilities",
            "who are you",
            "what is your name",
            "tell me what you can do",
            "what can roger do",
            "help",
            "how are you",
            "what time is it",
            "hello",
            "hi",
            "thanks",
            "thank you"
        ]

        if conversationalPhrases.contains(where: { lower.contains($0) }) {
            return true
        }

        // Knowledge QA questions like "what is docker", "why postgresql"
        if lower.hasPrefix("what is ") || lower.hasPrefix("what are ") || lower.hasPrefix("why ") || lower.hasPrefix("explain ") || lower.hasPrefix("how does ") {
            if !lower.contains("on my screen") && !lower.contains("on the screen") && !lower.contains("status") {
                return true
            }
        }

        return false
    }

    private func isVisualQuery(_ lower: String) -> Bool {
        return lower.contains("on my screen") ||
               lower.contains("on the screen") ||
               lower.contains("read my screen") ||
               lower.contains("inspect screen") ||
               lower.contains("check my screen") ||
               lower.contains("what's on my screen") ||
               lower.contains("what is on my screen") ||
               lower.contains("describe my screen") ||
               lower.contains("current webpage")
    }

    private func isDirectAction(_ lower: String) -> Bool {
        if lower.hasPrefix("open safari") || lower.hasPrefix("launch safari") ||
           lower.hasPrefix("lock screen") || lower.hasPrefix("lock my screen") ||
           lower.hasPrefix("capture screen") || lower.hasPrefix("take screenshot") ||
           lower.hasPrefix("set volume") || lower.hasPrefix("mute volume") {
            return true
        }
        return false
    }

    // MARK: - Compound Segment Detection

    private func detectCompoundSegments(_ text: String) -> [String]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        // 0. Speech-aware conversational prefix detection (unpunctuated or punctuated)
        let conversationalPrefixes = [
            "what can you do",
            "who are you",
            "what can you help me with",
            "what can you help with",
            "tell me what you can do",
            "how can you help me",
            "what are your capabilities",
            "what can roger do"
        ]

        for prefix in conversationalPrefixes {
            if lower.hasPrefix(prefix) {
                let prefixLen = prefix.count
                if lower.count > prefixLen {
                    let prefixIndex = text.index(text.startIndex, offsetBy: prefixLen)
                    let prefixRaw = String(text[..<prefixIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                    var remainder = String(text[prefixIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)

                    remainder = cleanLeadingConjunctions(remainder)

                    if !remainder.isEmpty {
                        return [prefixRaw, remainder]
                    }
                }
            }
        }

        // 1. Explicit punctuation splits (e.g. "What can you do? Create a folder...")
        if trimmed.contains("?") || trimmed.contains(";") {
            let parts = splitByPunctuation(trimmed)
            if parts.count > 1 && isLegitimateCompoundSplit(parts) {
                return parts
            }
        }

        // 2. Comma or conjunction splits (e.g. "What can you do, and create a folder...")
        let compoundSeparators = [
            ", and ",
            " and ",
            ", then ",
            " after that ",
            ", as well as "
        ]

        for sep in compoundSeparators {
            if let range = lower.range(of: sep) {
                let leftIndex = text.index(text.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: range.lowerBound))
                let rightIndex = text.index(text.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: range.upperBound))

                let left = String(text[..<leftIndex]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
                var right = String(text[rightIndex...]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))

                // Strip leading "then" or "also" if remaining
                let lowerRight = right.lowercased()
                if lowerRight.hasPrefix("then ") {
                    right = String(right.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if lowerRight.hasPrefix("also ") {
                    right = String(right.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                }

                let candidates = [left, right].filter { !$0.isEmpty }
                if isLegitimateCompoundSplit(candidates) {
                    return candidates
                }
            }
        }

        return nil
    }

    private func cleanLeadingConjunctions(_ text: String) -> String {
        var result = text.trimmingCharacters(in: CharacterSet(charactersIn: "?!,;.").union(.whitespacesAndNewlines))
        let lower = result.lowercased()

        if lower.hasPrefix("and ") {
            result = String(result.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if lower.hasPrefix("then ") {
            result = String(result.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if lower.hasPrefix("also ") {
            result = String(result.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return result.trimmingCharacters(in: CharacterSet(charactersIn: "?!,;.").union(.whitespacesAndNewlines))
    }

    private func splitByPunctuation(_ text: String) -> [String] {
        var segments: [String] = []
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: "?;"))
        for s in sentences {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                segments.append(t)
            }
        }
        return segments
    }

    private func isLegitimateCompoundSplit(_ parts: [String]) -> Bool {
        guard parts.count >= 2 else { return false }
        let p1 = parts[0].lowercased()
        let p2 = parts[1].lowercased()

        // Guard against false-positive splitting of single multi-step tasks:
        // "Create a folder and name it Vedant" -> DO NOT SPLIT
        if p2.hasPrefix("make it") || p2.hasPrefix("name it") || p2.hasPrefix("call it") || p2.hasPrefix("name the folder") || p2.hasPrefix("click ") || p2.hasPrefix("open it") {
            return false
        }

        // "Create a folder and then open it" -> DO NOT SPLIT
        if (p1.hasPrefix("create") || p1.hasPrefix("make")) && (p2.hasPrefix("open it") || p2.hasPrefix("then open it")) {
            return false
        }

        return true
    }

    private func isDependentSegment(_ segment: String, previousCategory: CategoryHint?) -> Bool {
        let lower = segment.lowercased()
        if lower.contains("current webpage") || lower.contains("the screen") || lower.contains("open it") || lower.contains("that file") || lower.contains("that folder") {
            return true
        }
        return false
    }
}
