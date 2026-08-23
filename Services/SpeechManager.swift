import Foundation
import Speech
import AVFoundation

/// Manages native macOS speech-to-text recognition segments and audio metering with structured lifecycle tracking.
@Observable
@MainActor
public final class SpeechManager: NSObject, SFSpeechRecognizerDelegate {
    public private(set) var transcript: String = ""
    public private(set) var audioLevel: Float = 0.0
    public private(set) var isListening: Bool = false
    public private(set) var isAuthorized: Bool = false
    public private(set) var permissionError: String?
    public private(set) var isTestingMode: Bool = false

    public var onSegmentComplete: ((String) -> Void)?
    public var onPartialTranscript: ((String) -> Void)?
    public var silenceTimeoutSeconds: Double = 1.4

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()

    private var silenceTimer: Timer?
    private var fallbackTimer: Timer?
    private var onFinalTranscript: ((String) -> Void)?
    private var activeGenerationId = UUID()
    private var activeSegmentId = UUID()
    private var sessionCounter: Int = 0
    private var currentSessionTag: String = ""

    /// Preserves the latest non-empty partial transcript in case final recognition returns an empty string.
    private var latestValidPartialTranscript: String = ""

    public override init() {
        super.init()
    }

    private func getSpeechRecognizer() -> SFSpeechRecognizer? {
        if speechRecognizer == nil {
            speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
            speechRecognizer?.delegate = self
        }
        return speechRecognizer
    }

    public func setAuthorizedForTesting(_ authorized: Bool = true) {
        self.isAuthorized = authorized
        self.permissionError = nil
        self.isTestingMode = authorized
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

    public func startListening(onFinalTranscript: @escaping (String) -> Void) {
        self.onSegmentComplete = nil
        self.onPartialTranscript = nil
        startListeningSession(onFinalTranscript: onFinalTranscript, onSegmentComplete: nil)
    }

    public func startListeningSession(
        onFinalTranscript: ((String) -> Void)? = nil,
        onSegmentComplete: ((String) -> Void)? = nil
    ) {
        stopListeningImmediately()

        sessionCounter += 1
        let sessionTag = String(format: "[Voice %02d]", sessionCounter)
        currentSessionTag = sessionTag
        print("\(sessionTag) session created")

        let genId = UUID()
        self.activeGenerationId = genId
        self.activeSegmentId = UUID()
        self.onFinalTranscript = onFinalTranscript
        if let onSegmentComplete {
            self.onSegmentComplete = onSegmentComplete
        }
        self.transcript = ""
        self.latestValidPartialTranscript = ""
        self.audioLevel = 0.0

        if isTestingMode {
            isListening = true
            print("\(sessionTag) starting mock listening session (testing mode)")
            return
        }

        Task {
            if !isAuthorized {
                print("\(sessionTag) requesting permissions")
                let ok = await requestPermissions()
                guard ok else {
                    print("\(sessionTag) permissions denied or failed")
                    return
                }
            }

            guard let recognizer = self.getSpeechRecognizer(), recognizer.isAvailable else {
                self.permissionError = "Speech recognition is temporarily unavailable."
                print("\(sessionTag) speech recognizer unavailable")
                return
            }

            print("\(sessionTag) microphone starting")
            let inputNode = self.audioEngine.inputNode
            inputNode.removeTap(onBus: 0)

            let busFormat = inputNode.inputFormat(forBus: 0)
            let format: AVAudioFormat
            if busFormat.sampleRate > 0 && busFormat.channelCount > 0 {
                format = busFormat
            } else {
                guard let fallback = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 1, interleaved: false) else {
                    self.permissionError = "Invalid audio input format."
                    print("\(sessionTag) invalid input format fallback failed")
                    return
                }
                format = fallback
            }

            self.setupRecognitionTask(for: genId, segmentId: self.activeSegmentId, recognizer: recognizer, sessionTag: sessionTag)

            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                let level = Self.calculateAudioLevel(from: buffer)
                Task { @MainActor [weak self] in
                    guard let self, self.activeGenerationId == genId else { return }
                    self.audioLevel = level
                }
                self?.recognitionRequest?.append(buffer)
            }

            do {
                self.audioEngine.prepare()
                try self.audioEngine.start()
                self.isListening = true
                print("\(sessionTag) audio engine started & listening active")
            } catch {
                print("\(sessionTag) could not start audio engine: \(error.localizedDescription)")
                self.permissionError = "Could not start audio engine: \(error.localizedDescription)"
                self.stopListeningImmediately()
            }
        }
    }

    /// Transparently restarts a new recognition segment within the active logical PTT session.
    public func restartRecognitionSegment() {
        guard isListening else { return }

        let genId = activeGenerationId
        let newSegmentId = UUID()
        self.activeSegmentId = newSegmentId
        self.transcript = ""
        self.latestValidPartialTranscript = ""

        let tag = currentSessionTag.isEmpty ? "[Voice]" : currentSessionTag
        print("\(tag) restarting recognition segment within active PTT session")

        if isTestingMode {
            return
        }

        guard let recognizer = getSpeechRecognizer(), recognizer.isAvailable else { return }

        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil

        setupRecognitionTask(for: genId, segmentId: newSegmentId, recognizer: recognizer, sessionTag: tag)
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

        fallbackTimer?.invalidate()
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.finishSpeechAndSubmit(for: currentGen, finalResultText: nil, tag: tag)
            }
        }
    }

    public func stopListeningImmediately() {
        guard isListening || audioEngine.isRunning || recognitionTask != nil || silenceTimer != nil || fallbackTimer != nil else {
            return
        }

        let tag = currentSessionTag.isEmpty ? "[Voice]" : currentSessionTag
        print("\(tag) session invalidated & cleaning up")

        activeGenerationId = UUID()
        activeSegmentId = UUID()
        silenceTimer?.invalidate()
        silenceTimer = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil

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

    private func setupRecognitionTask(for genId: UUID, segmentId: UUID, recognizer: SFSpeechRecognizer, sessionTag: String) {
        let request = SFSpeechAudioBufferRecognitionRequest()
        self.recognitionRequest = request
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        print("\(sessionTag) recognition task starting")
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.activeGenerationId == genId, self.activeSegmentId == segmentId, self.isListening else { return }

                if let result {
                    let rawText = result.bestTranscription.formattedString
                    let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

                    if !trimmed.isEmpty {
                        self.latestValidPartialTranscript = trimmed
                        if self.transcript != trimmed {
                            self.transcript = trimmed
                            print("\(sessionTag) transcript partial: \"\(trimmed)\"")
                            self.onPartialTranscript?(trimmed)
                        }
                    }

                    self.resetSilenceTimer(for: genId, segmentId: segmentId, tag: sessionTag)

                    if result.isFinal {
                        print("\(sessionTag) recognition final result received: \"\(trimmed)\"")
                        self.completeSegment(for: genId, segmentId: segmentId, text: trimmed, tag: sessionTag)
                    }
                }

                if let error {
                    print("\(sessionTag) recognition error: \(error.localizedDescription)")
                    self.completeSegment(for: genId, segmentId: segmentId, text: nil, tag: sessionTag)
                }
            }
        }
    }

    private func resetSilenceTimer(for generation: UUID, segmentId: UUID, tag: String) {
        silenceTimer?.invalidate()
        let timeout = max(0.5, silenceTimeoutSeconds)
        silenceTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeGenerationId == generation, self.activeSegmentId == segmentId, self.isListening else { return }
                print("\(tag) silence detected (\(timeout)s threshold)")
                self.completeSegment(for: generation, segmentId: segmentId, text: nil, tag: tag)
            }
        }
    }

    private func completeSegment(for generation: UUID, segmentId: UUID, text: String?, tag: String) {
        guard activeGenerationId == generation, activeSegmentId == segmentId else { return }

        // Invalidate segmentId so duplicate callbacks (e.g. final result + silence timer) cannot commit twice
        self.activeSegmentId = UUID()
        silenceTimer?.invalidate()
        silenceTimer = nil

        let trimmedFinal = (text ?? transcript).trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedSegmentText: String
        if !trimmedFinal.isEmpty {
            selectedSegmentText = trimmedFinal
        } else if !latestValidPartialTranscript.isEmpty {
            selectedSegmentText = latestValidPartialTranscript
        } else {
            selectedSegmentText = ""
        }

        if let onSegmentComplete {
            print("\(tag) recognition segment completed: \"\(selectedSegmentText)\"")
            onSegmentComplete(selectedSegmentText)
        } else {
            finishSpeechAndSubmit(for: generation, finalResultText: selectedSegmentText, tag: tag)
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
        } else {
            selectedTranscript = ""
        }

        let callback = onFinalTranscript
        stopListeningImmediately()

        if !selectedTranscript.isEmpty {
            print("\(tag) submitting recognized input to conversation engine")
            callback?(selectedTranscript)
        }
    }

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
