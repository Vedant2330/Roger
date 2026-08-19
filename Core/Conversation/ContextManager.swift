import Foundation

// MARK: - Referent Data Models

public enum ReferentType: String, Codable, Sendable {
    case folder
    case file
    case application
    case taskResult
    case textSelection
}

public enum ReferentValidityState: String, Codable, Sendable {
    case valid
    case unverified
    case invalid
}

public struct StructuredReferent: Codable, Equatable, Sendable {
    public let id: UUID
    public let type: ReferentType
    public let displayName: String
    public let pathOrLocation: String?
    public let associatedTaskID: UUID?
    public let createdAt: Date
    public var lastReferencedAt: Date
    public var relevanceScore: Float
    public var validityState: ReferentValidityState

    public init(
        id: UUID = UUID(),
        type: ReferentType,
        displayName: String,
        pathOrLocation: String? = nil,
        associatedTaskID: UUID? = nil,
        createdAt: Date = Date(),
        lastReferencedAt: Date = Date(),
        relevanceScore: Float = 1.0,
        validityState: ReferentValidityState = .valid
    ) {
        self.id = id
        self.type = type
        self.displayName = displayName
        self.pathOrLocation = pathOrLocation
        self.associatedTaskID = associatedTaskID
        self.createdAt = createdAt
        self.lastReferencedAt = lastReferencedAt
        self.relevanceScore = relevanceScore
        self.validityState = validityState
    }
}

public struct ReferentSummary: Codable, Equatable, Sendable {
    public let referentKey: String
    public let type: ReferentType
    public let displayName: String
    public let pathOrLocation: String?

    public init(referentKey: String, type: ReferentType, displayName: String, pathOrLocation: String? = nil) {
        self.referentKey = referentKey
        self.type = type
        self.displayName = displayName
        self.pathOrLocation = pathOrLocation
    }

    public init(referent: StructuredReferent) {
        self.referentKey = "ref_\(referent.displayName.lowercased().replacingOccurrences(of: " ", with: "_"))"
        self.type = referent.type
        self.displayName = referent.displayName
        self.pathOrLocation = referent.pathOrLocation
    }
}

public enum ReferentResolutionResult: Equatable, Sendable {
    case resolved(referent: StructuredReferent)
    case ambiguous(candidates: [StructuredReferent])
    case unresolved(reason: String)
}

public struct ContextSnapshot: Sendable, Equatable {
    public let dialogHistory: [TurnHistoryItem]
    public let activeTask: ActiveTaskSummary?
    public let lastCompletedTask: ActiveTaskSummary?
    public let candidateReferents: [ReferentSummary]
    public let timestamp: Date

    public init(
        dialogHistory: [TurnHistoryItem],
        activeTask: ActiveTaskSummary?,
        lastCompletedTask: ActiveTaskSummary?,
        candidateReferents: [ReferentSummary],
        timestamp: Date = Date()
    ) {
        self.dialogHistory = dialogHistory
        self.activeTask = activeTask
        self.lastCompletedTask = lastCompletedTask
        self.candidateReferents = candidateReferents
        self.timestamp = timestamp
    }
}

// MARK: - ContextManager

/// MainActor-isolated authority for turn history, candidate referent registry, and evidence-based referent resolution.
/// ContextManager is NOT an executor, intent router, TaskManager, or long-term persistent store.
@MainActor
public final class ContextManager {
    public let maxHistoryTurns: Int
    public var minConfidenceThreshold: Float
    public var minMarginThreshold: Float

    private var history: [TurnHistoryItem] = []
    private var referents: [UUID: StructuredReferent] = [:]
    private var lastCompletedTaskSummary: ActiveTaskSummary?
    public private(set) var activeGenerationID: UUID?

    public init(
        maxHistoryTurns: Int = 6,
        minConfidenceThreshold: Float = 0.50,
        minMarginThreshold: Float = 0.15
    ) {
        self.maxHistoryTurns = maxHistoryTurns
        self.minConfidenceThreshold = minConfidenceThreshold
        self.minMarginThreshold = minMarginThreshold
    }

    // MARK: - Generation ID Tracking & Protection

    public func setGenerationID(_ generationID: UUID?) {
        self.activeGenerationID = generationID
    }

    public func isGenerationValid(_ generationID: UUID?) -> Bool {
        guard let activeID = activeGenerationID, let providedID = generationID else {
            return true
        }
        return activeID == providedID
    }

    // MARK: - Turn History Management

    public func recordUserTurn(_ text: String, generationID: UUID? = nil) {
        if let genID = generationID {
            activeGenerationID = genID
        }
        let item = TurnHistoryItem(role: "user", text: text, timestamp: Date(), generationID: generationID)
        history.append(item)
        trimHistory()
        extractAndRegisterReferents(from: text)
    }

    public func recordAssistantTurn(_ text: String, generationID: UUID? = nil) {
        if let genID = generationID, !isGenerationValid(genID) {
            // Reject stale generation update
            return
        }
        let item = TurnHistoryItem(role: "assistant", text: text, timestamp: Date(), generationID: generationID)
        history.append(item)
        trimHistory()
    }

    public func getHistory() -> [TurnHistoryItem] {
        return history
    }

    public func clearHistory() {
        history.removeAll()
    }

    private func trimHistory() {
        while history.count > maxHistoryTurns {
            history.removeFirst()
        }
    }

    // MARK: - Referent Registry & Lifecycle

    @discardableResult
    public func registerReferent(
        type: ReferentType,
        displayName: String,
        pathOrLocation: String? = nil,
        associatedTaskID: UUID? = nil,
        validityState: ReferentValidityState = .valid
    ) -> StructuredReferent {
        // Check if an exact matching referent exists by displayName and type
        if let existing = referents.values.first(where: { $0.type == type && $0.displayName.lowercased() == displayName.lowercased() }) {
            var updated = existing
            updated.lastReferencedAt = Date()
            updated.relevanceScore = 1.0
            updated.validityState = validityState
            referents[existing.id] = updated
            return updated
        }

        // Creating a new object does NOT invalidate prior objects of the same type (e.g. Reports & Archives co-exist).
        let referent = StructuredReferent(
            type: type,
            displayName: displayName,
            pathOrLocation: pathOrLocation,
            associatedTaskID: associatedTaskID,
            createdAt: Date(),
            lastReferencedAt: Date(),
            relevanceScore: 1.0,
            validityState: validityState
        )
        referents[referent.id] = referent
        return referent
    }

    public func invalidateReferent(id: UUID) {
        guard var referent = referents[id] else { return }
        referent.validityState = .invalid
        referents[id] = referent
    }

    public func touchReferent(id: UUID) {
        guard var referent = referents[id] else { return }
        referent.lastReferencedAt = Date()
        referents[id] = referent
    }

    public func updateReferentTimestamp(id: UUID, date: Date) {
        guard var referent = referents[id] else { return }
        referent.lastReferencedAt = date
        referents[id] = referent
    }

    public func allReferents() -> [StructuredReferent] {
        Array(referents.values)
    }

    public func validReferents() -> [StructuredReferent] {
        referents.values.filter { $0.validityState != .invalid }
    }

    // MARK: - Task State Integration

    public func recordCompletedTask(summary: ActiveTaskSummary) {
        self.lastCompletedTaskSummary = summary
        if let goal = summary.goal {
            extractAndRegisterReferents(from: goal, taskID: summary.taskID)
        }
    }

    public func recordCancelledTask(taskID: UUID) {
        // Invalidates only uncompleted referents associated explicitly with the cancelled task
        for (id, referent) in referents {
            if referent.associatedTaskID == taskID && referent.validityState == .unverified {
                invalidateReferent(id: id)
            }
        }
    }

    // MARK: - Referent Scoring & Resolution

    /// Deterministic, evidence-based relevance scoring function.
    public func calculateRelevance(
        referent: StructuredReferent,
        pronounOrQuery: String,
        expectedType: ReferentType? = nil,
        activeTaskID: UUID? = nil,
        now: Date = Date()
    ) -> Float {
        let lowerQuery = pronounOrQuery.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Recency Score (W = 0.40)
        let elapsed = max(0, now.timeIntervalSince(referent.lastReferencedAt))
        // Smooth decay over time: 1.0 at 0s down to ~0.2 over 10 minutes
        let recencyScore: Float = Float(1.0 / (1.0 + (elapsed / 300.0)))

        // 2. Task Association Score (W = 0.30)
        let taskScore: Float
        if let assocID = referent.associatedTaskID {
            if assocID == activeTaskID {
                taskScore = 1.0
            } else if assocID == lastCompletedTaskSummary?.taskID {
                taskScore = 0.9
            } else {
                taskScore = 0.3
            }
        } else {
            taskScore = 0.1
        }

        // 3. Type Compatibility Score (W = 0.20)
        let typeScore: Float
        if let expected = expectedType {
            typeScore = (referent.type == expected) ? 1.0 : 0.0
        } else {
            let isLocationQuery = lowerQuery.contains("there") || lowerQuery.contains("where") || lowerQuery.contains("in it")
            let isFolderQuery = lowerQuery.contains("folder") || lowerQuery.contains("directory")
            let isFileQuery = lowerQuery.contains("file") || lowerQuery.contains("document")
            let isAppQuery = lowerQuery.contains("app") || lowerQuery.contains("application")

            if isLocationQuery {
                typeScore = (referent.type == .folder) ? 1.0 : (referent.type == .file ? 0.5 : 0.1)
            } else if isFolderQuery {
                typeScore = (referent.type == .folder) ? 1.0 : 0.0
            } else if isFileQuery {
                typeScore = (referent.type == .file) ? 1.0 : 0.0
            } else if isAppQuery {
                typeScore = (referent.type == .application) ? 1.0 : 0.0
            } else {
                // Generic pronouns "it", "that", "this" match any type equally well
                typeScore = 1.0
            }
        }

        // 4. Explicit Mention Score (W = 0.10)
        let mentionScore: Float
        let lowerName = referent.displayName.lowercased()
        if lowerQuery == lowerName || lowerQuery.contains(lowerName) {
            mentionScore = 1.0
        } else if !lowerName.isEmpty && lowerQuery.components(separatedBy: .whitespaces).contains(lowerName) {
            mentionScore = 0.8
        } else {
            mentionScore = 0.0
        }

        let wRecency: Float = 0.40
        let wTask: Float = 0.30
        let wType: Float = 0.20
        let wMention: Float = 0.10

        return (wRecency * recencyScore) + (wTask * taskScore) + (wType * typeScore) + (wMention * mentionScore)
    }

    /// Evaluates candidate referents against user query and returns structured resolution result.
    public func resolveReferent(
        pronounOrQuery: String,
        expectedType: ReferentType? = nil,
        activeTaskID: UUID? = nil
    ) -> ReferentResolutionResult {
        let candidates = validReferents()
        guard !candidates.isEmpty else {
            return .unresolved(reason: "No valid candidates registered in ContextManager")
        }

        var scored = candidates.map { referent -> (StructuredReferent, Float) in
            let score = calculateRelevance(
                referent: referent,
                pronounOrQuery: pronounOrQuery,
                expectedType: expectedType,
                activeTaskID: activeTaskID
            )
            var copy = referent
            copy.relevanceScore = score
            return (copy, score)
        }

        scored.sort { $0.1 > $1.1 }

        let topCandidate = scored[0].0
        let topScore = scored[0].1

        guard topScore >= minConfidenceThreshold else {
            return .unresolved(reason: "Top candidate '\(topCandidate.displayName)' score (\(topScore)) below confidence threshold (\(minConfidenceThreshold))")
        }

        if scored.count == 1 {
            touchReferent(id: topCandidate.id)
            return .resolved(referent: topCandidate)
        }

        let runnerUpScore = scored[1].1
        let margin = topScore - runnerUpScore

        if margin >= minMarginThreshold {
            touchReferent(id: topCandidate.id)
            return .resolved(referent: topCandidate)
        } else {
            let topTwo = [scored[0].0, scored[1].0]
            return .ambiguous(candidates: topTwo)
        }
    }

    // MARK: - Referent Evidence Extraction Helper

    /// Lightweight conservative entity extractor from natural text with filesystem target verification.
    public func extractAndRegisterReferents(from text: String, taskID: UUID? = nil) {
        let lower = text.lowercased()

        // Pattern 1: "called <Name>", "named <Name>", "folder <Name>", "file <Name>"
        let keywords = ["called ", "named ", "folder ", "file "]
        for kw in keywords {
            if let range = lower.range(of: kw) {
                let substring = text[range.upperBound...]
                let words = substring.components(separatedBy: .whitespacesAndNewlines)
                if let candidate = words.first, !candidate.isEmpty {
                    let firstCleaned = candidate.trimmingCharacters(in: CharacterSet(charactersIn: ".!?,;\"'"))
                    let firstLower = firstCleaned.lowercased()
                    let stopWords = ["a", "the", "on", "my", "in", "to", "for", "with", "this", "that", "called", "named"]
                    var targetName = firstCleaned
                    if (firstLower == "called" || firstLower == "named") && words.count > 1 {
                        targetName = words[1].trimmingCharacters(in: CharacterSet(charactersIn: ".!?,;\"'"))
                    }
                    let lowerName = targetName.lowercased()
                    if !targetName.isEmpty && !stopWords.contains(lowerName) {
                        var path: String? = nil
                        var targetType: ReferentType
                        var validity: ReferentValidityState

                        if lower.contains("desktop") {
                            let home = FileManager.default.homeDirectoryForCurrentUser.path
                            let candidatePath = "\(home)/Desktop/\(targetName)"
                            path = candidatePath

                            var isDir: ObjCBool = false
                            let exists = FileManager.default.fileExists(atPath: candidatePath, isDirectory: &isDir)
                            if exists {
                                targetType = isDir.boolValue ? .folder : .file
                                validity = .valid
                            } else {
                                targetType = lower.contains("file") ? .file : .folder
                                validity = .unverified
                            }
                        } else {
                            targetType = lower.contains("file") ? .file : .folder
                            validity = .unverified
                        }

                        registerReferent(
                            type: targetType,
                            displayName: targetName,
                            pathOrLocation: path,
                            associatedTaskID: taskID,
                            validityState: validity
                        )
                    }
                }
            }
        }
    }

    // MARK: - Context Snapshot

    public func getSnapshot(activeSnapshot: TaskSnapshot? = nil) -> ContextSnapshot {
        let activeSummary: ActiveTaskSummary?
        if let snap = activeSnapshot {
            activeSummary = ActiveTaskSummary(taskID: snap.taskID, state: snap.state.rawValue, goal: snap.originalRequest)
        } else {
            activeSummary = nil
        }

        let topReferents = validReferents()
            .sorted(by: { $0.lastReferencedAt > $1.lastReferencedAt })
            .prefix(5)
            .map { ReferentSummary(referent: $0) }

        return ContextSnapshot(
            dialogHistory: history,
            activeTask: activeSummary,
            lastCompletedTask: lastCompletedTaskSummary,
            candidateReferents: Array(topReferents),
            timestamp: Date()
        )
    }
}
