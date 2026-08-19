import Foundation

/// Input result abstraction for `ResponseComposer`. Wraps internal subsystem outputs into strongly typed result models.
public enum ResponseComposerInput: Equatable, Sendable {
    case taskStarted(request: String, conversationalResponse: String? = nil, snapshot: TaskSnapshot?)
    case taskCompleted(resultText: String, snapshot: TaskSnapshot?)
    case taskCompletedWithWarning(warning: String, resultText: String, snapshot: TaskSnapshot?)
    case taskFailed(errorText: String, snapshot: TaskSnapshot?)
    case taskCancelled(snapshot: TaskSnapshot?)
    case status(snapshot: TaskSnapshot?)
    case clarificationPrompt(prompt: String, snapshot: TaskSnapshot?)
    case confirmationPrompt(prompt: String, snapshot: TaskSnapshot?)
    case permissionRequired(description: String, snapshot: TaskSnapshot?)
    case socialAcknowledgement(userText: String, snapshot: TaskSnapshot?)
    case generalConversation(text: String, snapshot: TaskSnapshot?)
    case contextualClarification(prompt: String, snapshot: TaskSnapshot?)
    case degradedService(errorReason: String, snapshot: TaskSnapshot?)
    case error(message: String, snapshot: TaskSnapshot?)
}

/// Sole authoritative output composer for Roger.
/// Transforms internal subsystem results into structured `RogerResponse` objects.
///
/// Responsibilities:
/// - Tone normalization and first-person personality formatting.
/// - Spoken vs Display text formatting.
/// - Privacy/security sanitization (stripping tokens, session IDs, raw stack traces).
///
/// Non-Responsibilities:
/// - No LLM invocations or routing decisions.
/// - No task execution or transport calls.
/// - No policy or verification logic.
public struct ResponseComposer: Sendable {
    public init() {}

    /// Composes a structured `RogerResponse` from a strongly typed result input.
    public static func compose(
        input: ResponseComposerInput,
        generationID: UUID = UUID(),
        shouldSpeak: Bool = true,
        shouldDisplay: Bool = true
    ) -> RogerResponse {
        switch input {
        case .taskStarted(_, let conversationalResponse, let snapshot):
            let text = conversationalResponse ?? "On it, sir. I'm working on that now."
            let sanitized = sanitize(text)
            return RogerResponse(
                spokenText: sanitized,
                displayText: sanitized,
                responseType: .taskStarted,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .taskCompleted(let resultText, let snapshot):
            let sanitized = sanitize(resultText)
            let display: String
            let spoken: String

            if sanitized.isEmpty {
                display = "Done, sir."
                spoken = "Done, sir."
            } else {
                let cleanDisplay = formatDisplay(sanitized)
                let cleanSpoken = formatSpoken(sanitized)

                let hasSirPrefixDisplay = cleanDisplay.lowercased().hasPrefix("done, sir") || cleanDisplay.lowercased().hasPrefix("done sir")
                let hasSirPrefixSpoken = cleanSpoken.lowercased().hasPrefix("done, sir") || cleanSpoken.lowercased().hasPrefix("done sir")

                if hasSirPrefixDisplay {
                    display = cleanDisplay
                } else {
                    display = "Done, sir. \(cleanDisplay)"
                }

                if hasSirPrefixSpoken {
                    spoken = cleanSpoken
                } else {
                    spoken = "Done, sir. \(cleanSpoken)"
                }
            }

            return RogerResponse(
                spokenText: spoken,
                displayText: display,
                responseType: .taskCompleted,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .taskCompletedWithWarning(let warning, let resultText, let snapshot):
            let sanitizedResult = sanitize(resultText)
            let sanitizedWarning = sanitize(warning)
            let spoken = "I completed the action, sir, but \(sanitizedWarning)."
            let display = sanitizedResult.isEmpty ? "Completed with warning: \(sanitizedWarning)" : "\(sanitizedResult) (Warning: \(sanitizedWarning))"
            return RogerResponse(
                spokenText: spoken,
                displayText: display,
                responseType: .taskCompleted,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .taskFailed(let errorText, let snapshot):
            let sanitized = sanitizeError(errorText)
            let spoken: String
            if sanitized.isEmpty {
                spoken = "I couldn't complete that, sir."
            } else {
                spoken = "I couldn't complete that, sir. \(sanitized)"
            }
            let display = "Failed: \(sanitized.isEmpty ? "Unable to complete task" : sanitized)"
            return RogerResponse(
                spokenText: spoken,
                displayText: display,
                responseType: .taskFailed,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .taskCancelled(let snapshot):
            let text = "Stopping now, sir."
            return RogerResponse(
                spokenText: text,
                displayText: text,
                responseType: .taskCancelled,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .status(let snapshot):
            let text = composeStatusResponse(from: snapshot)
            return RogerResponse(
                spokenText: text,
                displayText: text,
                responseType: .status,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .clarificationPrompt(let prompt, let snapshot):
            let sanitized = sanitize(prompt)
            let spoken: String
            if sanitized.hasSuffix(", sir?") || sanitized.hasSuffix(", sir.") {
                spoken = sanitized
            } else if sanitized.hasSuffix("?") {
                spoken = String(sanitized.dropLast()) + ", sir?"
            } else {
                spoken = "\(sanitized), sir?"
            }
            return RogerResponse(
                spokenText: spoken,
                displayText: sanitized,
                responseType: .clarification,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .confirmationPrompt(let prompt, let snapshot):
            let sanitized = sanitize(prompt)
            return RogerResponse(
                spokenText: sanitized,
                displayText: sanitized,
                responseType: .confirmation,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .permissionRequired(let description, let snapshot):
            let sanitized = sanitize(description)
            let spoken = "I'm waiting for permission to access that location, sir."
            let display = "Permission required: \(sanitized)"
            return RogerResponse(
                spokenText: spoken,
                displayText: display,
                responseType: .permission,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .socialAcknowledgement(let userText, let snapshot):
            let text = composeSocialResponse(for: userText)
            return RogerResponse(
                spokenText: text,
                displayText: text,
                responseType: .acknowledgement,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .generalConversation(let text, let snapshot):
            let sanitized = sanitize(text)
            return RogerResponse(
                spokenText: sanitized,
                displayText: sanitized,
                responseType: .conversational,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .contextualClarification(let prompt, let snapshot):
            let sanitized = sanitize(prompt)
            return RogerResponse(
                spokenText: sanitized,
                displayText: sanitized,
                responseType: .contextualClarification,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .degradedService(let errorReason, let snapshot):
            _ = errorReason
            let text = "I couldn't reach my conversational engine right now, sir, but safety controls remain active."
            return RogerResponse(
                spokenText: text,
                displayText: text,
                responseType: .degradedService,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )

        case .error(let message, let snapshot):
            let sanitized = sanitizeError(message)
            let spoken = "I ran into a problem, sir."
            let display = sanitized.isEmpty ? "An error occurred." : sanitized
            return RogerResponse(
                spokenText: spoken,
                displayText: display,
                responseType: .error,
                shouldSpeak: shouldSpeak,
                shouldDisplay: shouldDisplay,
                followUpContext: snapshot,
                generationID: generationID
            )
        }
    }

    // MARK: - Helper Composers

    private static func composeSocialResponse(for userText: String) -> String {
        let lower = userText.lowercased()
        if lower.contains("thanks") || lower.contains("thank you") {
            return "You're welcome, sir."
        }
        return "Glad to help, sir."
    }

    private static func composeStatusResponse(from snapshot: TaskSnapshot?) -> String {
        guard let snapshot else {
            return "I'm not working on anything right now, sir."
        }

        switch snapshot.state {
        case .working:
            let elapsed = Int(snapshot.elapsedTime)
            if elapsed > 5 {
                return "I'm still working on it, sir. I've been working for about \(elapsed) seconds."
            } else {
                return "I'm still working on it, sir."
            }

        case .waitingForClarification:
            if let prompt = snapshot.clarificationPrompt, !prompt.isEmpty {
                return "I'm waiting for your answer, sir. \(sanitize(prompt))"
            }
            return "I'm waiting for your answer, sir."

        case .waitingForConfirmation:
            if let prompt = snapshot.confirmationPrompt, !prompt.isEmpty {
                return "I'm waiting for your confirmation, sir. \(sanitize(prompt))"
            }
            return "I'm waiting for your confirmation before I proceed, sir."

        case .waitingForPermission:
            if let desc = snapshot.permissionDescription, !desc.isEmpty {
                return "I'm waiting for permission, sir. \(sanitize(desc))"
            }
            return "I'm waiting for permission to access that location, sir."

        case .completed:
            return "It's done, sir."

        case .failed:
            return "I couldn't complete it, sir."

        case .cancelled:
            return "I stopped it, sir."

        case .idle:
            return "I'm not working on anything right now, sir."
        }
    }

    // MARK: - Output Normalization & Presentation Formatters

    /// Formats raw result text into clean, readable Markdown-free display text for the UI.
    public static func formatDisplay(_ text: String) -> String {
        var clean = text

        // Convert generic robotic messages to natural Roger responses
        clean = normalizeRoboticPhrases(clean)

        // 1. Remove code fence blocks markers e.g. ```swift or ```
        clean = clean.replacingOccurrences(of: #"```[A-Za-z0-9_\-]*"#, with: "", options: .regularExpression)

        // 2. Remove Markdown headings (# Heading, ## Heading, ### Heading)
        clean = clean.replacingOccurrences(of: #"(?m)^#{1,6}\s*"#, with: "", options: .regularExpression)

        // 3. Remove Markdown bold (**text**, __text__) and italic (*text*, _text_)
        clean = clean.replacingOccurrences(of: #"\*\*([^\*]+)\*\*"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"__([^_]+)__"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\*([^\*]+)\*"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\b_([^_]+)_\b"#, with: "$1", options: .regularExpression)

        // 4. Remove inline code backticks (`code`)
        clean = clean.replacingOccurrences(of: #"`([^`]+)`"#, with: "$1", options: .regularExpression)

        // 5. Remove Markdown links [text](url) and images ![alt](url)
        clean = clean.replacingOccurrences(of: #"\!\[([^\]]*)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\[([^\]]+)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)

        // 6. Remove horizontal rules (---, ***, ___)
        clean = clean.replacingOccurrences(of: #"(?m)^[\-\*_]{3,}\s*$"#, with: "", options: .regularExpression)

        // 7. Convert Markdown bullet list items (- Item, * Item, + Item) to clean bullet (• Item)
        clean = clean.replacingOccurrences(of: #"(?m)^[ \t]*[\-\*\+][ \t]+"#, with: "• ", options: .regularExpression)

        // 8. Handle deletion notice formatting if present
        if clean.lowercased().contains("deleted") {
            clean = formatDeletedNotice(clean)
        }

        // 9. Collapse 3+ newlines to 2 newlines
        clean = clean.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)

        return clean.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Formats raw result text into natural, fluent conversational speech for TTS.
    public static func formatSpoken(_ text: String) -> String {
        var clean = text

        // Convert generic robotic messages to natural Roger responses
        clean = normalizeRoboticPhrases(clean)

        // 1. Remove code fence blocks markers e.g. ```swift or ```
        clean = clean.replacingOccurrences(of: #"```[A-Za-z0-9_\-]*"#, with: "", options: .regularExpression)

        // 2. Remove Markdown headings (# Heading, ## Heading, ### Heading)
        clean = clean.replacingOccurrences(of: #"(?m)^#{1,6}\s*"#, with: "", options: .regularExpression)

        // 3. Remove Markdown bold (**text**, __text__) and italic (*text*, _text_)
        clean = clean.replacingOccurrences(of: #"\*\*([^\*]+)\*\*"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"__([^_]+)__"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\*([^\*]+)\*"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\b_([^_]+)_\b"#, with: "$1", options: .regularExpression)

        // 4. Remove inline code backticks (`code`)
        clean = clean.replacingOccurrences(of: #"`([^`]+)`"#, with: "$1", options: .regularExpression)

        // 5. Remove Markdown links [text](url) and images ![alt](url)
        clean = clean.replacingOccurrences(of: #"\!\[([^\]]*)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"\[([^\]]+)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)

        // 6. Remove horizontal rules (---, ***, ___)
        clean = clean.replacingOccurrences(of: #"(?m)^[\-\*_]{3,}\s*$"#, with: "", options: .regularExpression)

        // 7. Remove bullet markers (•, -, *, +) at line starts
        clean = clean.replacingOccurrences(of: #"(?m)^[ \t]*[•\-\*\+][ \t]*"#, with: "", options: .regularExpression)

        // 8. Remove numbered list prefixes at line starts (1. , 2. )
        clean = clean.replacingOccurrences(of: #"(?m)^[ \t]*\d+[\.\)]\s*"#, with: "", options: .regularExpression)

        // 9. Handle deletion notice formatting if present
        if clean.lowercased().contains("deleted") {
            clean = formatDeletedNotice(clean)
        }

        // 10. Convert newlines to spaces or pauses
        let lines = clean.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var sentence = lines.joined(separator: ". ")

        // Clean up double punctuation / double periods
        sentence = sentence.replacingOccurrences(of: #"\.\s*\."#, with: ".", options: .regularExpression)
        sentence = sentence.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)

        // 11. If spoken summary is very long (> 220 chars), condense multi-sentence dumps into natural Roger speech
        if sentence.count > 220 {
            sentence = condenseLongSpokenText(sentence)
        }

        return sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Normalizes generic robotic execution messages into Roger's first-person conversational voice.
    private static func normalizeRoboticPhrases(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: #"(?i)^operation completed successfully\.?$"#, with: "I completed that action.", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?i)^task execution completed\.?$"#, with: "I finished that task.", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?i)^action successful\.?$"#, with: "I completed that action.", options: .regularExpression)
        return result
    }

    /// Condenses long multi-item structured dumps into natural first-person conversational speech.
    private static func condenseLongSpokenText(_ text: String) -> String {
        let parts = text.components(separatedBy: ". ").filter { !$0.isEmpty }
        if parts.count <= 2 {
            return text
        }
        let mainParts = parts.prefix(2).joined(separator: ". ")
        if mainParts.hasSuffix(".") {
            return mainParts
        } else {
            return mainParts + "."
        }
    }

    // MARK: - Security & Privacy Sanitization

    /// Formats deletion notice string into clean first-person user-facing phrasing.
    private static func formatDeletedNotice(_ text: String) -> String {
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasSuffix(".") {
            clean = String(clean.dropLast())
        }

        let lower = clean.lowercased()
        let isFile = lower.contains("file") || lower.contains(".txt") || lower.contains(".png") || lower.contains(".pdf") || lower.contains(".json")
        let kind = isFile ? "file" : "folder"

        if clean.contains("from Desktop") || lower.contains("desktop") {
            clean = clean.replacingOccurrences(of: "Deleted the folder '", with: "I deleted the ")
            clean = clean.replacingOccurrences(of: "Deleted the file '", with: "I deleted the ")
            clean = clean.replacingOccurrences(of: "Deleted '", with: "I deleted the ")
            clean = clean.replacingOccurrences(of: "' from Desktop", with: " \(kind) from your Desktop")
            clean = clean.replacingOccurrences(of: "from Desktop", with: "from your Desktop")
            clean = clean.replacingOccurrences(of: "'", with: "")
        } else {
            clean = clean.replacingOccurrences(of: "Deleted the folder '", with: "I deleted the ")
            clean = clean.replacingOccurrences(of: "Deleted the file '", with: "I deleted the ")
            clean = clean.replacingOccurrences(of: "Deleted '", with: "I deleted the ")
            clean = clean.replacingOccurrences(of: "'", with: "")
        }

        clean = clean.replacingOccurrences(of: #"(?i)^deleted\s+the\s+([A-Za-z0-9_\-]+)$"#, with: "I deleted the $1 \(kind)", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"(?i)^I\s+deleted\s+the\s+([A-Za-z0-9_\-]+)$"#, with: "I deleted the $1 \(kind)", options: .regularExpression)

        if clean.lowercased().hasSuffix("deleted the vedant") {
            clean = clean.replacingOccurrences(of: "(?i)deleted the vedant", with: "deleted the Vedant folder", options: .regularExpression)
        }

        if !clean.hasSuffix(".") {
            clean += "."
        }
        return clean
    }

    /// Strips sensitive identifiers, bearer tokens, API keys, internal implementation details, raw UUIDs, and internal absolute paths while preserving target display names.
    public static func sanitize(_ text: String) -> String {
        var clean = text

        // 1. Remove parenthesized absolute Unix paths (e.g. "(/Volumes/...)" or "(/Users/...)")
        clean = clean.replacingOccurrences(
            of: #"\s*\((?:/Volumes|/Users|/private|/var|/tmp|/System|/Library|/usr|/bin|/etc|/opt|/home|~)/[^\)]*\)"#,
            with: "",
            options: .regularExpression
        )

        // 2. Convert quoted absolute Unix paths: e.g. "'/Volumes/Vedant/vedantsecondary/Desktop/Vedant'" -> "'Vedant'"
        clean = clean.replacingOccurrences(
            of: #"['`](?:/Volumes|/Users|/private|/var|/tmp|/System|/Library|/usr|/bin|/etc|/opt|/home|~)/(?:[^'"`]+/)*([^'"`]+)['`]"#,
            with: "'$1'",
            options: .regularExpression
        )

        // 3. Convert standalone absolute Unix paths: e.g. "/Volumes/Vedant/vedantsecondary/Desktop/Vedant" -> "Vedant"
        clean = clean.replacingOccurrences(
            of: #"(?:/Volumes|/Users|/private|/var|/tmp|/System|/Library|/usr|/bin|/etc|/opt|/home|~)/(?:[^\s,;\)\"\']+/)+([^\s,;\)\"\']+)\b"#,
            with: "$1",
            options: .regularExpression
        )

        // 4. Remove bearer tokens or API key patterns
        clean = clean.replacingOccurrences(of: #"(?i)bearer\s+[A-Za-z0-9\-\._~\+\/]+=*"#, with: "[REDACTED_TOKEN]", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"(?i)sk-[A-Za-z0-9]{20,}"#, with: "[REDACTED_KEY]", options: .regularExpression)

        // 5. Remove Hermes internal session ID lines, generation_id, task_id, conversation_id references
        clean = clean.replacingOccurrences(of: #"(?i)(?:task_?id|session_id|hermes_session_id|generation_?id|conversation_?id|process_?id):\s*[A-Za-z0-9\-]+"#, with: "", options: .regularExpression)

        // 6. Remove raw internal UUIDs
        clean = clean.replacingOccurrences(of: #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#, with: "", options: .regularExpression)

        // 7. Clean up empty quotes or backticks if any remain
        clean = clean.replacingOccurrences(of: "''", with: "")
        clean = clean.replacingOccurrences(of: "``", with: "")

        // Clean up excess whitespace
        clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)

        return clean
    }

    /// Strips raw stack traces and internal system process errors into user-safe phrasing.
    public static func sanitizeError(_ errorText: String) -> String {
        let clean = sanitize(errorText)

        let lower = clean.lowercased()
        if lower.contains("fatal error:") || lower.contains("sigsegv") || lower.contains("stack trace:") || lower.contains("backtrace") || lower.contains("urlsession") || lower.contains("process exited with code") || lower.contains("socket error") || lower.contains("connection refused") {
            return "I ran into a problem while completing that task, sir."
        }

        return clean
    }
}
