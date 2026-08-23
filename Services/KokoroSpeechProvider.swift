import Foundation
import AVFoundation

/// Local neural TTS provider using Kokoro-82M via a persistent Python worker subprocess.
/// Falls back gracefully if the worker is unavailable.
public final class KokoroSpeechProvider: NSObject, SpeechProvider, AVAudioPlayerDelegate, @unchecked Sendable {
    public let name = "Kokoro"

    private let stateLock = NSLock()
    private let ipcLock = NSLock()
    private var isCancelled = false
    private var activeAudioPlayer: AVAudioPlayer?
    private var activeTempFileURL: URL?
    private var activeFinishCallback: (@Sendable () -> Void)?
    private var isWorkerRunning = false
    private var workerProcess: Process?
    private var workerStdin: Pipe?
    private var workerStdout: Pipe?

    public override init() {
        super.init()
    }

    public func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        await stop()

        stateLock.withLock {
            self.isCancelled = false
        }

        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            onFinish?()
            return
        }

        let requestId = UUID().uuidString.lowercased()
        let request: [String: Any] = [
            "id": requestId,
            "text": cleaned,
            "voice": Self.resolveVoice(),
            "speed": Self.resolveSpeed()
        ]

        let requestData = try JSONSerialization.data(withJSONObject: request)
        guard var lineData = requestData as Data? else {
            throw SpeechProviderError.networkError("Failed to serialize Kokoro request")
        }
        lineData.append(Data([0x0a])) // newline

        // IPC operations (ensuring worker running, sending request, reading response) must be serialized
        let (status, payload) = try ipcLock.withLock { () -> (UInt8, Data) in
            ensureWorkerRunning()

            guard let stdin = workerStdin, let stdout = workerStdout else {
                throw SpeechProviderError.networkError("Kokoro worker not available")
            }

            stdin.fileHandleForWriting.write(lineData)

            return try readResponse(from: stdout, expectedRequestId: requestId)
        }

        let isStale = stateLock.withLock { self.isCancelled }
        if isStale {
            print("[TTS] Kokoro generation completed after cancellation — discarding audio payload")
            return
        }

        guard status == 0 else {
            let errorMsg = String(data: payload, encoding: .utf8) ?? "Unknown error"
            throw SpeechProviderError.networkError("Kokoro: \(errorMsg)")
        }

        guard !payload.isEmpty else {
            onFinish?()
            return
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("roger_kokoro_\(UUID().uuidString).wav")
        try payload.write(to: tempURL, options: .atomic)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            do {
                let player = try AVAudioPlayer(contentsOf: tempURL)
                player.delegate = self
                player.prepareToPlay()

                let wasCancelled = self.stateLock.withLock { () -> Bool in
                    if self.isCancelled { return true }
                    self.activeAudioPlayer = player
                    self.activeTempFileURL = tempURL
                    self.activeFinishCallback = onFinish
                    return false
                }

                if wasCancelled {
                    Self.cleanupTempFile(at: tempURL)
                    print("[TTS] Kokoro audio player cancelled before playback start — discarding")
                    continuation.resume()
                    return
                }

                guard player.play() else {
                    Self.cleanupTempFile(at: tempURL)
                    continuation.resume(throwing: SpeechProviderError.audioPlaybackError("AVAudioPlayer play() failed"))
                    return
                }

                print("[TTS] Kokoro playback started")
                continuation.resume()
            } catch {
                Self.cleanupTempFile(at: tempURL)
                continuation.resume(throwing: SpeechProviderError.audioPlaybackError(error.localizedDescription))
            }
        }
    }

    public func stop() async {
        let (player, tempURL) = stateLock.withLock { () -> (AVAudioPlayer?, URL?) in
            self.isCancelled = true
            let player = self.activeAudioPlayer
            let tempURL = self.activeTempFileURL

            self.activeAudioPlayer = nil
            self.activeTempFileURL = nil
            self.activeFinishCallback = nil

            return (player, tempURL)
        }

        if let player, player.isPlaying {
            player.stop()
        }

        if let tempURL {
            Self.cleanupTempFile(at: tempURL)
        }
    }

    // MARK: - AVAudioPlayerDelegate

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let (tempURL, callback) = stateLock.withLock { () -> (URL?, (@Sendable () -> Void)?) in
            let tempURL = self.activeTempFileURL
            let callback = self.activeFinishCallback

            self.activeAudioPlayer = nil
            self.activeTempFileURL = nil
            self.activeFinishCallback = nil

            return (tempURL, callback)
        }

        if let tempURL {
            Self.cleanupTempFile(at: tempURL)
        }

        callback?()
    }

    public nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let tempURL = stateLock.withLock { () -> URL? in
            let tempURL = self.activeTempFileURL
            self.activeAudioPlayer = nil
            self.activeTempFileURL = nil
            self.activeFinishCallback = nil
            return tempURL
        }

        if let tempURL {
            Self.cleanupTempFile(at: tempURL)
        }
    }

    // MARK: - Worker Management

    /// Lazily start the Kokoro worker process if it's not already running.
    private func ensureWorkerRunning() {
        if isWorkerRunning {
            if let process = workerProcess, process.isRunning { return }
            // Previous process died; clean up
            isWorkerRunning = false
            workerProcess = nil
            workerStdin = nil
            workerStdout = nil
        }

        guard let pythonPath = resolvePythonPath(),
              let workerPath = resolveWorkerPath() else {
            print("[TTS] Kokoro worker not found — python: \(resolvePythonPath() ?? "nil"), worker: \(resolveWorkerPath() ?? "nil")")
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath)
        process.arguments = [workerPath]
        process.currentDirectoryURL = URL(fileURLWithPath: "/tmp")

        var env = ProcessInfo.processInfo.environment
        env["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        process.environment = env

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()

        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        // Log worker stderr to console for diagnostics
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let msg = String(data: data, encoding: .utf8) {
                let trimmed = msg.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    print("[TTS] Kokoro worker: \(trimmed)")
                }
            }
        }

        process.terminationHandler = { [weak self] _ in
            self?.stateLock.withLock {
                self?.isWorkerRunning = false
            }
        }

        do {
            try process.run()
            workerProcess = process
            workerStdin = stdinPipe
            workerStdout = stdoutPipe
            stateLock.withLock {
                isWorkerRunning = true
            }
            print("[TTS] Kokoro worker started (PID \(process.processIdentifier))")
        } catch {
            print("[TTS] Failed to start Kokoro worker: \(error.localizedDescription)")
            workerProcess = nil
            workerStdin = nil
            workerStdout = nil
        }
    }

    /// Terminate the worker process gracefully.
    private func terminateWorker() {
        let process = workerProcess
        let stdin = workerStdin

        stateLock.withLock {
            isWorkerRunning = false
            workerProcess = nil
            workerStdin = nil
            workerStdout = nil
        }

        if let stdin {
            let exitCmd = "EXIT\n".data(using: .utf8) ?? Data()
            stdin.fileHandleForWriting.write(exitCmd)
        }

        if let process, process.isRunning {
            // Give worker up to 1 second to exit gracefully
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) {
                if process.isRunning {
                    process.terminate()
                }
            }
        }
    }

    // MARK: - Response Reading

    /// Reads exactly `count` bytes from the given FileHandle, looping across partial POSIX pipe reads.
    private func readExact(count: Int, from handle: FileHandle) throws -> Data {
        var buffer = Data()
        buffer.reserveCapacity(count)

        while buffer.count < count {
            let needed = count - buffer.count
            let chunk: Data?
            if #available(macOS 10.15, *) {
                chunk = try handle.read(upToCount: needed)
            } else {
                chunk = handle.readData(ofLength: needed)
            }

            guard let chunk, !chunk.isEmpty else {
                throw SpeechProviderError.networkError("Kokoro worker pipe closed or EOF while reading \(count) bytes (read \(buffer.count) bytes)")
            }
            buffer.append(chunk)
        }

        return buffer
    }

    /// Read a framed binary response from the worker's stdout, matching expected UUID.
    private func readResponse(from stdout: Pipe, expectedRequestId: String) throws -> (status: UInt8, payload: Data) {
        let handle = stdout.fileHandleForReading
        let expectedUUIDBytes: Data
        if let uuid = UUID(uuidString: expectedRequestId) {
            var uuidBytes = uuid.uuid
            expectedUUIDBytes = Data(bytes: &uuidBytes, count: 16)
        } else {
            expectedUUIDBytes = Data(repeating: 0, count: 16)
        }

        var attempts = 0
        let maxStaleAttempts = 5

        while attempts < maxStaleAttempts {
            attempts += 1

            // 1. Read exact 21 header bytes: 4 (magic) + 16 (uuid) + 1 (status)
            let headerData: Data
            do {
                headerData = try readExact(count: 21, from: handle)
            } catch {
                print("[TTS] Kokoro worker pipe read error: \(error.localizedDescription)")
                terminateWorker()
                throw error
            }

            // 2. Verify magic bytes
            guard headerData.prefix(4) == Data("ROGR".utf8) else {
                print("[TTS] Kokoro worker returned invalid header. Magic mismatch: expected 'ROGR'")
                terminateWorker()
                throw SpeechProviderError.networkError("Kokoro worker returned invalid header")
            }

            let responseUUID = headerData.subdata(in: 4..<20)
            let status = headerData[20]

            // 3. Read exact 4 payload length bytes
            let lenData: Data
            do {
                lenData = try readExact(count: 4, from: handle)
            } catch {
                print("[TTS] Kokoro worker payload length read error: \(error.localizedDescription)")
                terminateWorker()
                throw error
            }

            let payloadLength = Int(lenData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian })

            // 4. Read exact payload bytes
            let payload: Data
            if payloadLength > 0 {
                do {
                    payload = try readExact(count: payloadLength, from: handle)
                } catch {
                    print("[TTS] Kokoro worker payload data read error: \(error.localizedDescription)")
                    terminateWorker()
                    throw error
                }
            } else {
                payload = Data()
            }

            // 5. If UUID matches, return this response
            if responseUUID == expectedUUIDBytes {
                return (status, payload)
            } else {
                print("[TTS] Kokoro worker: discarding response for stale UUID \(responseUUID.map { String(format: "%02x", $0) }.joined())")
            }
        }

        terminateWorker()
        throw SpeechProviderError.networkError("Kokoro worker: exceeded maximum stale response attempts")
    }

    // MARK: - Path Resolution

    /// Resolve the Python 3.11 executable path.
    private func resolvePythonPath() -> String? {
        if let envPath = ProcessInfo.processInfo.environment["KOKORO_PYTHON"],
           !envPath.isEmpty {
            return envPath
        }

        // Search paths in priority order
        let searchPaths = [
            "/Volumes/Vedant/vedantsecondary/Projects/Roger/.venv-kokoro/bin/python",
            "/usr/local/bin/python3.11",
            "/Volumes/Vedant/vedantsecondary/homebrew/bin/python3.11"
        ]

        for path in searchPaths {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }

        return nil
    }

    /// Resolve the kokoro_worker.py path.
    private func resolveWorkerPath() -> String? {
        if let envPath = ProcessInfo.processInfo.environment["KOKORO_WORKER"],
           !envPath.isEmpty {
            return envPath
        }

        // The worker lives in Hermes/ relative to the project root
        let searchPaths = [
            "/Volumes/Vedant/vedantsecondary/Projects/Roger/Hermes/kokoro_worker.py"
        ]

        for path in searchPaths {
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }

        return nil
    }

    // MARK: - Configuration

    /// Resolve the Kokoro voice from environment or default.
    public static func resolveVoice() -> String {
        if let envVoice = ProcessInfo.processInfo.environment["KOKORO_VOICE"], !envVoice.isEmpty {
            return envVoice.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "am_michael"
    }

    /// Resolve the Kokoro speaking speed from environment or default.
    public static func resolveSpeed() -> Double {
        if let envSpeed = ProcessInfo.processInfo.environment["KOKORO_SPEED"],
           let speed = Double(envSpeed) {
            return speed
        }
        return 1.0
    }

    private static func cleanupTempFile(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    deinit {
        terminateWorker()
    }
}
