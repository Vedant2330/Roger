import Foundation

/// CLI-based transport that communicates with Hermes via `hermes chat`.
public final class HermesCLITransport: HermesTransport, @unchecked Sendable {
    private let hermesURL: URL?

    private let stateLock = NSLock()
    private var activeProcess: Process?
    private var isCancelledFlag: Bool = false

    public init(hermesURL: URL? = nil) {
        self.hermesURL = hermesURL
    }

    public func sendRequest(_ query: String, sessionId: String? = nil) async throws -> HermesResponse {
        let url = hermesURL ?? HermesLocator.findHermes()
        guard let url else {
            throw HermesTransportError.executableNotFound
        }

        let process = Process()
        process.executableURL = url

        var arguments = ["chat", "-q", query, "--quiet", "--source", "roger"]
        if let sessionId {
            arguments += ["--resume", sessionId]
        }
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        setActiveProcess(process)

        defer {
            clearActiveProcess(process)
        }

        do {
            try process.run()
        } catch {
            throw HermesTransportError.processFailed(error.localizedDescription)
        }

        // Wait for completion using async continuation
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { [weak self] proc in
                guard let self else { return }

                let wasCancelled = self.getIsCancelled()
                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: stderrData, encoding: .utf8) ?? ""

                let exitCode = proc.terminationStatus

                if wasCancelled || exitCode == 143 || exitCode == 130 {
                    continuation.resume(returning: HermesResponse(
                        text: "",
                        sessionId: nil,
                        exitCode: 143,
                        error: "Request cancelled"
                    ))
                    return
                }

                let parsedSessionId = Self.parseSessionId(from: stderr)
                let responseText = Self.parseResponse(from: stdout)
                let error = exitCode != 0 ? Self.parseError(from: stdout) : nil

                continuation.resume(returning: HermesResponse(
                    text: responseText,
                    sessionId: parsedSessionId,
                    exitCode: exitCode,
                    error: error
                ))
            }
        }
    }

    /// Idempotent cancellation of the active Roger-owned Hermes process.
    public func cancelCurrentRequest() async {
        let proc = markCancelledAndGetProcess()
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

        clearActiveProcess(proc)
    }

    public func checkAvailability() async -> Bool {
        HermesLocator.isAvailable
    }

    // MARK: - Synchronized State Helpers

    private func setActiveProcess(_ process: Process) {
        stateLock.withLock {
            self.activeProcess = process
            self.isCancelledFlag = false
        }
    }

    private func clearActiveProcess(_ process: Process) {
        stateLock.withLock {
            if self.activeProcess === process {
                self.activeProcess = nil
            }
        }
    }

    private func markCancelledAndGetProcess() -> Process? {
        stateLock.withLock {
            self.isCancelledFlag = true
            return self.activeProcess
        }
    }

    private func getIsCancelled() -> Bool {
        stateLock.withLock {
            self.isCancelledFlag
        }
    }

    // MARK: - Parsing

    /// Parse `session_id: <id>` from stderr.
    private static func parseSessionId(from stderr: String) -> String? {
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
    private static func parseResponse(from stdout: String) -> String {
        stdout.split(separator: "\n")
            .filter { !$0.hasPrefix("Warning:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extract error text from stdout on non-zero exit.
    private static func parseError(from stdout: String) -> String {
        let text = parseResponse(from: stdout)
        return text.isEmpty ? "Unknown error" : text
    }
}
