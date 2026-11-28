import AVFoundation
import Observation
import Speech

/// Voice capture for quick add (requirement 1). Recognition runs on device when the
/// language supports it; audio is never stored.
@MainActor
@Observable
final class VoiceCapture {
    enum State: Equatable {
        case idle
        case listening
        case denied
        case unavailable
    }

    private(set) var state: State = .idle
    private(set) var transcript = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceTimer: Task<Void, Never>?

    var isListening: Bool { state == .listening }

    func toggle(onFinish: @escaping (String) -> Void) {
        if isListening { stop(onFinish: onFinish) } else { Task { await start(onFinish: onFinish) } }
    }

    func start(onFinish: @escaping (String) -> Void) async {
        let speech = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard speech == .authorized, mic else {
            state = .denied
            Analytics.shared.log("voice_denied")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: AppLanguage.current.locale) ?? SFSpeechRecognizer(),
              recognizer.isAvailable else {
            state = .unavailable
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            request.addsPunctuation = true
            self.request = request

            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            transcript = ""
            state = .listening
            Analytics.shared.log("voice_started")

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        self.restartSilenceTimer(onFinish: onFinish)
                        if result.isFinal { self.stop(onFinish: onFinish) }
                    } else if error != nil {
                        self.stop(onFinish: onFinish)
                    }
                }
            }
        } catch {
            state = .unavailable
            cleanUp()
        }
    }

    /// Stops by itself after 2 seconds of silence, so one tap is enough.
    private func restartSilenceTimer(onFinish: @escaping (String) -> Void) {
        silenceTimer?.cancel()
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.stop(onFinish: onFinish)
        }
    }

    func stop(onFinish: (String) -> Void) {
        guard state == .listening else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        cleanUp()
        state = .idle
        if !text.isEmpty { onFinish(text) }
    }

    private func cleanUp() {
        silenceTimer?.cancel()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
