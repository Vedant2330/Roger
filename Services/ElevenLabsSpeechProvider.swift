import Foundation
import AVFoundation

/// Primary high-quality TTS speech provider via ElevenLabs API with secure environment key loading.
public final class ElevenLabsSpeechProvider: NSObject, SpeechProvider, AVAudioPlayerDelegate, @unchecked Sendable {
    public let name = "ElevenLabs"

    private let stateLock = NSLock()
    private var activeDataTask: URLSessionDataTask?
    private var activeAudioPlayer: AVAudioPlayer?
    private var activeTempFileURL: URL?
    private var activeFinishCallback: (@Sendable () -> Void)?

    public override init() {
        super.init()
    }

    public func speak(_ text: String, onFinish: (@Sendable () -> Void)?) async throws {
        await stop()

        let apiKey = Self.resolveApiKey()
        guard let apiKey, !apiKey.isEmpty else {
            throw SpeechProviderError.missingApiKey
        }

        let voiceId = Self.resolveVoiceId()
        let modelId = Self.resolveModelId()

        print("[TTS] Voice: \(voiceId)")

        guard let url = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voiceId)/stream") else {
            throw SpeechProviderError.invalidEndpoint
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 5.0

        let bodyPayload: [String: Any] = [
            "text": text,
            "model_id": modelId,
            "voice_settings": [
                "stability": 0.5,
                "similarity_boost": 0.75
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: bodyPayload)

        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.timeoutIntervalForRequest = 5.0
        sessionConfig.timeoutIntervalForResource = 8.0
        let session = URLSession(configuration: sessionConfig)

        let audioData: Data = try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: SpeechProviderError.networkError(error.localizedDescription))
                    return
                }

                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.resume(throwing: SpeechProviderError.networkError("Invalid HTTP response"))
                    return
                }

                guard httpResponse.statusCode == 200, let data else {
                    let errMsg = String(data: data ?? Data(), encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
                    continuation.resume(throwing: SpeechProviderError.httpError(statusCode: httpResponse.statusCode, message: errMsg))
                    return
                }

                print("[TTS] Audio received")
                continuation.resume(returning: data)
            }

            self.stateLock.withLock {
                self.activeDataTask = task
            }
            task.resume()
        }

        // Save data to temporary file for AVAudioPlayer playback
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("roger_tts_\(UUID().uuidString).mp3")

        try audioData.write(to: tempURL, options: .atomic)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            do {
                let player = try AVAudioPlayer(contentsOf: tempURL)
                player.delegate = self
                player.prepareToPlay()

                self.stateLock.withLock {
                    self.activeAudioPlayer = player
                    self.activeTempFileURL = tempURL
                    self.activeFinishCallback = onFinish
                }

                guard player.play() else {
                    Self.cleanupTempFile(at: tempURL)
                    continuation.resume(throwing: SpeechProviderError.audioPlaybackError("AVAudioPlayer play() failed"))
                    return
                }

                print("[TTS] Playback started")
                continuation.resume()
            } catch {
                Self.cleanupTempFile(at: tempURL)
                continuation.resume(throwing: SpeechProviderError.audioPlaybackError(error.localizedDescription))
            }
        }
    }

    public func stop() async {
        let (task, player, tempURL) = stateLock.withLock { () -> (URLSessionDataTask?, AVAudioPlayer?, URL?) in
            let task = activeDataTask
            let player = activeAudioPlayer
            let tempURL = activeTempFileURL

            activeDataTask = nil
            activeAudioPlayer = nil
            activeTempFileURL = nil
            activeFinishCallback = nil

            return (task, player, tempURL)
        }

        task?.cancel()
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
            let tempURL = activeTempFileURL
            let callback = activeFinishCallback

            activeAudioPlayer = nil
            activeTempFileURL = nil
            activeFinishCallback = nil

            return (tempURL, callback)
        }

        if let tempURL {
            Self.cleanupTempFile(at: tempURL)
        }

        callback?()
    }

    public nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let tempURL = stateLock.withLock { () -> URL? in
            let tempURL = activeTempFileURL
            activeAudioPlayer = nil
            activeTempFileURL = nil
            activeFinishCallback = nil
            return tempURL
        }

        if let tempURL {
            Self.cleanupTempFile(at: tempURL)
        }
    }

    // MARK: - Environment Secret & Config Loaders

    /// Resolve ElevenLabs API Key from process environment or ~/.hermes/.env
    public static func resolveApiKey() -> String? {
        if let envKey = ProcessInfo.processInfo.environment["ELEVENLABS_API_KEY"], !envKey.isEmpty {
            return envKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return readDotEnvValue(key: "ELEVENLABS_API_KEY")
    }

    /// Resolve ElevenLabs Model ID (defaults to eleven_flash_v2_5)
    public static func resolveModelId() -> String {
        if let envModel = ProcessInfo.processInfo.environment["ELEVENLABS_MODEL"], !envModel.isEmpty {
            return envModel.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let fileModel = readDotEnvValue(key: "ELEVENLABS_MODEL"), !fileModel.isEmpty {
            return fileModel
        }
        return "eleven_flash_v2_5"
    }

    /// Resolve ElevenLabs Voice ID (defaults to Roger - Laid-Back Casual Male Premade: CwhRBWXzGAHq8TQ4Fs17)
    public static func resolveVoiceId() -> String {
        if let envVoice = ProcessInfo.processInfo.environment["ELEVENLABS_VOICE_ID"], !envVoice.isEmpty {
            return envVoice.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let fileVoice = readDotEnvValue(key: "ELEVENLABS_VOICE_ID"), !fileVoice.isEmpty {
            return fileVoice
        }
        // "CwhRBWXzGAHq8TQ4Fs17": Roger - Laid-Back, Casual, Resonant (male premade voice accessible on Free tier)
        return "CwhRBWXzGAHq8TQ4Fs17"
    }

    private static func readDotEnvValue(key: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let envPaths = [
            home.appendingPathComponent(".hermes/.env").path,
            FileManager.default.currentDirectoryPath + "/.env"
        ]

        for path in envPaths {
            guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in content.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#") { continue }
                let parts = trimmed.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 && parts[0] == key {
                    let val = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    if !val.isEmpty { return val }
                }
            }
        }
        return nil
    }

    private static func cleanupTempFile(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
