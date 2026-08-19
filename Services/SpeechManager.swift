import Foundation
import Speech
import AVFoundation

/// Manages native macOS speech-to-text recognition and audio metering with structured session lifecycle tracking.
@Observable
@MainActor
public final class SpeechManager: NSObject, SFSpeechRecognizerDelegate {
    public private(set) var transcript: String = ""
    public private(set) var audioLevel: Float = 0.0
    public private(set) var isListening: Bool = false
    public private(set) var isAuthorized: Bool = false
    public private(set) var permissionError: String?

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()

    private var silenceTimer: Timer?
    private var fallbackTimer: Timer?
    private var onFinalTranscript: ((String) -> Void)?
    private var activeGenerationId = UUID()
    private var sessionCounter: Int = 0
    private var currentSessionTag: String = ""

    /// Preserves the latest non-empty partial transcript in case final recognition returns an empty string.
    private var latestValidPartialTranscript: String = ""

    public override init() {
        super.init()
        self.speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
        self.speechRecognizer?.delegate = self
    }

    // MARK: - Permission Setup

    public func requestPermissions() async -> Bool {
        let micAllowed = await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }

        guard micAllowed else {
            permissionError = "Microphone access denied. Please enable in System Settings."
            isAuthorized = false
            return false
        }

        let speechAllowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }

        guard speechAllowed else {
            permissionError = "Speech recognition access denied. Please enable in System Settings."
            isAuthorized = false
            return false
        }

        permissionError = nil
        isAuthorized = true
        return true
    }

    // MARK: - Listening Lifecycle

    public func startListening(onFinalTranscript: @escaping (String) -> Void) async {
        stopListeningImmediately()

        sessionCounter += 1
        let sessionTag = String(format: "[Voice %02d]", sessionCounter)
        currentSessionTag = sessionTag
        print("\(sessionTag) session created")

        if !isAuthorized {
            print("\(sessionTag) requesting permissions")
            let ok = await requestPermissions()
            guard ok else {
                print("\(sessionTag) permissions denied or failed")
                return
            }
        }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            permissionError = "Speech recognition is temporarily unavailable."
            print("\(sessionTag) speech recognizer unavailable")
            return
        }

        let genId = UUID()
        self.activeGenerationId = genId
        self.onFinalTranscript = onFinalTranscript
        self.transcript = ""
        self.latestValidPartialTranscript = ""
        self.audioLevel = 0.0

        print("\(sessionTag) microphone starting")
        let inputNode = audioEngine.inputNode

        // Unconditionally remove any stale tap on bus 0 before configuring a new one
        inputNode.removeTap(onBus: 0)

        // Verify valid input format to prevent 0 Hz / 0 channels crash on macOS
        let busFormat = inputNode.inputFormat(forBus: 0)
        let format: AVAudioFormat
        if busFormat.sampleRate > 0 && busFormat.channelCount > 0 {
            format = busFormat
        } else {
            guard let fallback = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 1, interleaved: false) else {
                permissionError = "Invalid audio input format."
                print("\(sessionTag) invalid input format fallback failed")
                return
            }
            format = fallback
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        self.recognitionRequest = request

        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        print("\(sessionTag) recognition task starting")
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.activeGenerationId == genId, self.isListening else { return }

                if let result {
                    let rawText = result.bestTranscription.formattedString
                    let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

                    if !trimmed.isEmpty {
                        self.latestValidPartialTranscript = trimmed
                        if self.transcript != trimmed {
                            self.transcript = trimmed
                            print("\(sessionTag) transcript partial: \"\(trimmed)\"")
                        }
                    }

                    self.resetSilenceTimer(for: genId, tag: sessionTag)

                    if result.isFinal {
                        print("\(sessionTag) recognition final result received: \"\(trimmed)\"")
                        self.finishSpeechAndSubmit(for: genId, finalResultText: trimmed, tag: sessionTag)
                    }
                }

                if let error {
                    print("\(sessionTag) recognition error: \(error.localizedDescription)")
                    self.finishSpeechAndSubmit(for: genId, finalResultText: nil, tag: sessionTag)
                }
            }
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            let level = Self.calculateAudioLevel(from: buffer)
            Task { @MainActor [weak self] in
                guard let self, self.activeGenerationId == genId else { return }
                self.audioLevel = level
            }
            request.append(buffer)
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            print("\(sessionTag) audio engine started & listening active")
        } catch {
            print("\(sessionTag) could not start audio engine: \(error.localizedDescription)")
            permissionError = "Could not start audio engine: \(error.localizedDescription)"
            stopListeningImmediately()
        }
    }

    public func stopListeningAndSubmit() {
        guard isListening else { return }
        let currentGen = activeGenerationId
        let tag = currentSessionTag
        print("\(tag) stopping recognition & submitting")

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()

        // macOS 0.4s fallback timer as per swiftui-expert macos-audio-concurrency guidelines
        fallbackTimer?.invalidate()
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.finishSpeechAndSubmit(for: currentGen, finalResultText: nil, tag: tag)
            }
        }
    }

    public func stopListeningImmediately() {
        // Only log and execute cleanup if active listening or audio resources are present
        guard isListening || audioEngine.isRunning || recognitionTask != nil || silenceTimer != nil || fallbackTimer != nil else {
            return
        }

        let tag = currentSessionTag.isEmpty ? "[Voice]" : currentSessionTag
        print("\(tag) session invalidated & cleaning up")

        activeGenerationId = UUID()
        silenceTimer?.invalidate()
        silenceTimer = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil

        // Unconditionally remove tap and stop audio engine
        audioEngine.inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.reset()

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        isListening = false
        audioLevel = 0.0
        onFinalTranscript = nil
        print("\(tag) cleanup complete")
    }

    // MARK: - Private Helpers

    private func resetSilenceTimer(for generation: UUID, tag: String) {
        silenceTimer?.invalidate()
        // Auto-submit after 1.4 seconds of continuous silence after speech
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeGenerationId == generation, self.isListening else { return }
                print("\(tag) silence detected (1.4s threshold)")
                self.stopListeningAndSubmit()
            }
        }
    }

    private func finishSpeechAndSubmit(for generation: UUID, finalResultText: String? = nil, tag: String) {
        guard activeGenerationId == generation, isListening || !transcript.isEmpty || !latestValidPartialTranscript.isEmpty else { return }

        let trimmedFinal = (finalResultText ?? transcript).trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedTranscript: String

        if !trimmedFinal.isEmpty {
            selectedTranscript = trimmedFinal
            print("\(tag) final recognition transcript: \"\(trimmedFinal)\"")
        } else if !latestValidPartialTranscript.isEmpty {
            selectedTranscript = latestValidPartialTranscript
            print("\(tag) final recognition transcript empty; preserving latest partial")
            print("\(tag) selected transcript: \"\(selectedTranscript)\"")
        } else {
            selectedTranscript = ""
            print("\(tag) final and partial transcripts empty")
        }

        let callback = onFinalTranscript
        stopListeningImmediately()

        if !selectedTranscript.isEmpty {
            print("\(tag) submitting recognized input to conversation engine")
            callback?(selectedTranscript)
        }
    }

    /// Calculate Float32 RMS audio level scaled x35 for dynamic SwiftUI waveform rendering.
    private static func calculateAudioLevel(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.0 }
        let channelDataValue = UnsafeBufferPointer(start: channelData, count: Int(buffer.frameLength))
        guard !channelDataValue.isEmpty else { return 0.0 }

        var sum: Float = 0.0
        for sample in channelDataValue {
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(buffer.frameLength))
        let scaled = rms * 35.0
        return min(max(scaled, 0.0), 1.0)
    }

    // MARK: - SFSpeechRecognizerDelegate

    public nonisolated func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        Task { @MainActor [weak self] in
            if !available && self?.isListening == true {
                print("[Voice] speech recognizer availability changed to false — stopping")
                self?.permissionError = "Speech recognition is temporarily unavailable."
                self?.stopListeningImmediately()
            }
        }
    }
}
