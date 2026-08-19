import Foundation

/// CLI-based transport that communicates asynchronously with Hermes via `hermes chat`.
public final class HermesCLITransport: HermesTransport, @unchecked Sendable {
    private let hermesURL: URL?

    private let stateLock = NSLock()
    private var activeProcess: Process?
    private var activeRequestUUID: UUID?
    private var isCancelledFlag: Bool = false

    public init(hermesURL: URL? = nil) {
        self.hermesURL = hermesURL
    }

    public func checkAvailability() async -> Bool {
        HermesLocator.isAvailable
    }

    public func sendRequest(_ query: String, sessionId: String? = nil) async throws -> HermesResponse {
        let stream = streamRequest(query, sessionId: sessionId, taskID: nil)
        for await event in stream {
            switch event {
            case .completed(let response):
                return response
            case .cancelled:
                return HermesResponse(text: "", sessionId: nil, exitCode: 143, error: "Request cancelled")
            case .failed(let error):
                throw HermesTransportError.processFailed(error)
            default:
                break
            }
        }
        throw HermesTransportError.cancelled
    }

    public func streamRequest(_ query: String, sessionId: String? = nil, taskID: UUID? = nil) -> AsyncStream<HermesTransportEvent> {
        let requestUUID = UUID()

        let url = hermesURL ?? HermesLocator.findHermes()
        guard let url, FileManager.default.isExecutableFile(atPath: url.path) else {
            return AsyncStream { continuation in
                continuation.yield(.failed(error: HermesTransportError.executableNotFound.localizedDescription))
                continuation.finish()
            }
        }

        let process = Process()
        process.executableURL = url

        var arguments = ["chat", "-q", query, "--quiet", "--source", "roger"]
        if let sessionId {
            arguments += ["--resume", sessionId]
        }
        process.arguments = arguments

        // Assign null device to stdin so Hermes closes turn without REPL hang
        process.standardInput = FileHandle.nullDevice

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return AsyncStream { continuation in
            var hasCompletedOrCancelled = false
            let finishLock = NSLock()

            let finishOnce: (HermesTransportEvent) -> Void = { event in
                finishLock.withLock {
                    guard !hasCompletedOrCancelled else { return }
                    hasCompletedOrCancelled = true
                    continuation.yield(event)
                    continuation.finish()
                }
            }

            self.setActiveProcess(process, requestUUID: requestUUID)

            do {
                try process.run()
            } catch {
                self.clearActiveProcess(process, requestUUID: requestUUID)
                finishOnce(.failed(error: error.localizedDescription))
                return
            }

            let pid = process.processIdentifier
            continuation.yield(.processStarted(pid: pid))

            process.terminationHandler = { [weak self] proc in
                guard let self else { return }

                let (wasCancelled, isActive) = self.stateLock.withLock {
                    (self.isCancelledFlag, self.activeRequestUUID == requestUUID)
                }

                let exitCode = proc.terminationStatus

                // Handle cancellation
                if wasCancelled || exitCode == 143 || exitCode == 130 || exitCode == 137 {
                    self.clearActiveProcess(proc, requestUUID: requestUUID)
                    finishOnce(.cancelled)
                    return
                }

                // If this process is no longer active (overridden by a newer request), finish stream safely as cancelled
                guard isActive else {
                    self.clearActiveProcess(proc, requestUUID: requestUUID)
                    finishOnce(.cancelled)
                    return
                }

                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: stderrData, encoding: .utf8) ?? ""

                let parsedSessionId = Self.parseSessionId(from: stderr)
                let responseText = Self.parseResponse(from: stdout)
                let errorText = exitCode != 0 ? Self.parseError(from: stdout, stderr: stderr) : nil

                if !stderr.isEmpty {
                    continuation.yield(.stderrReceived(text: stderr))
                }

                if let parsedSessionId {
                    continuation.yield(.sessionIdDiscovered(sessionId: parsedSessionId))
                }

                if !responseText.isEmpty {
                    continuation.yield(.stdoutReceived(text: responseText))
                }

                continuation.yield(.processExited(exitCode: exitCode))

                self.clearActiveProcess(proc, requestUUID: requestUUID)

                if exitCode == 0 {
                    let response = HermesResponse(
                        text: responseText,
                        sessionId: parsedSessionId,
                        exitCode: 0,
                        error: nil
                    )
                    finishOnce(.completed(response: response))
                } else {
                    finishOnce(.failed(error: errorText ?? "Hermes process exited with code \(exitCode)"))
                }
            }
        }
    }

    /// Idempotent cancellation of the active Roger-owned Hermes process.
    public func cancelCurrentRequest() async {
        let (proc, reqUUID) = markCancelledAndGetProcess()
        guard let proc, proc.isRunning else { return }

        let pid = proc.processIdentifier

        // 1. Send SIGTERM to the process and process group
        proc.terminate()

        if pid > 0 {
            kill(-pid, SIGTERM)
            kill(pid, SIGTERM)
        }

        // 2. Short grace period check for SIGKILL fallback
        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms

        if proc.isRunning && pid > 0 {
            kill(-pid, SIGKILL)
            kill(pid, SIGKILL)
        }

        if let reqUUID {
            clearActiveProcess(proc, requestUUID: reqUUID)
        }
    }

    // MARK: - Synchronized State Helpers

    private func setActiveProcess(_ process: Process, requestUUID: UUID) {
        stateLock.withLock {
            self.activeProcess = process
            self.activeRequestUUID = requestUUID
            self.isCancelledFlag = false
        }
    }

    private func clearActiveProcess(_ process: Process, requestUUID: UUID) {
        stateLock.withLock {
            if self.activeRequestUUID == requestUUID {
                self.activeProcess = nil
                self.activeRequestUUID = nil
            }
        }
    }

    private func markCancelledAndGetProcess() -> (Process?, UUID?) {
        stateLock.withLock {
            self.isCancelledFlag = true
            return (self.activeProcess, self.activeRequestUUID)
        }
    }

    private func getIsCancelled() -> Bool {
        stateLock.withLock {
            self.isCancelledFlag
        }
    }

    // MARK: - Parsing

    /// Parse `session_id: <id>` from stderr.
    public static func parseSessionId(from stderr: String) -> String? {
        for line in stderr.split(separator: "\n") {
            if line.hasPrefix("session_id:") {
                let id = line.dropFirst("session_id:".count)
                    .trimmingCharacters(in: .whitespaces)
                return id.isEmpty ? nil : String(id)
            }
        }
        return nil
    }

    /// Extract the actual response text from stdout, stripping warning lines.
    public static func parseResponse(from stdout: String) -> String {
        stdout.split(separator: "\n")
            .filter { !$0.hasPrefix("Warning:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extract error text from stdout or stderr on non-zero exit.
    public static func parseError(from stdout: String, stderr: String = "") -> String {
        let text = parseResponse(from: stdout)
        if !text.isEmpty {
            return text
        }
        let cleanStderr = stderr.split(separator: "\n")
            .filter { !$0.hasPrefix("Warning:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanStderr.isEmpty {
            return cleanStderr
        }
        return "Unknown error"
    }
}
