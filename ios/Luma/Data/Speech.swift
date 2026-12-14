import AVFoundation
import Foundation
import Observation
import Speech

/// On-device German dictation. Audio is never stored or uploaded; only the edited text is sent (with consent).
@Observable @MainActor
final class SpeechRecorder {
    enum State: Equatable { case idle, recording, finished, denied, unavailable }
    static let maxDuration: TimeInterval = 60

    var state: State = .idle
    var transcript = ""
    var level: Float = 0
    var elapsed: TimeInterval = 0

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Timer?
    private var started = Date()

    func start() async {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard speech == .authorized, microphone else { state = .denied; return }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { state = .unavailable; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            self.request = request
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { [weak self] buffer, _ in
                request.append(buffer)
                let level = Self.rms(buffer)
                Task { @MainActor in self?.level = level }
            }
            engine.prepare()
            try engine.start()
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let final = result?.isFinal ?? false
                Task { @MainActor in
                    guard let self else { return }
                    if let text { self.transcript = text }
                    if final || error != nil { self.finish() }
                }
            }
            transcript = ""
            started = Date()
            state = .recording
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.elapsed = Date().timeIntervalSince(self.started)
                    if self.elapsed >= Self.maxDuration { self.stop() }
                }
            }
        } catch {
            state = .unavailable
        }
    }

    func stop() {
        guard state == .recording else { return }
        request?.endAudio()
        finish()
    }

    func cancel() {
        task?.cancel()
        finish()
        transcript = ""
        state = .idle
    }

    private func finish() {
        timer?.invalidate(); timer = nil
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if state == .recording { state = .finished }
        level = 0
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count { sum += data[i] * data[i] }
        return min(1, sqrt(sum / Float(count)) * 8)
    }
}
