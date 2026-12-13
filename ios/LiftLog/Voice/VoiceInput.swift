import AVFoundation
import Foundation
import Observation
import Speech

/// Tap to talk: listens with Apple's speech recognition (helped by the person's
/// exercise names), stops by itself after a short pause, and hands back the text.
/// Music ducks while listening and comes back afterwards.
@MainActor
@Observable
final class VoiceInput {
    enum State: Equatable { case idle, listening, denied, unavailable }
    private(set) var state: State = .idle
    private(set) var transcript = ""
    private(set) var level: Float = 0
    /// When a pause will send what was heard; shown as a countdown so a breath mid-sentence doesn't cut you off.
    private(set) var sendAt: Date?
    /// Pause after the last word before sending. Same as the web version: people breathe between "warm-up" and the numbers.
    static let pause: Double = 3.0

    private let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?
    private var onDone: ((String) -> Void)?

    var isListening: Bool { state == .listening }
    /// Exercise names the person has logged; given to the recognizer as hints.
    var hints: [String] = []

    func toggle(onDone: @escaping (String) -> Void) async {
        if isListening { stop(send: true) } else { await start(onDone: onDone) }
    }

    func start(onDone: @escaping (String) -> Void) async {
        guard await authorize() else { state = .denied; return }
        guard let recognizer, recognizer.isAvailable else { state = .unavailable; return }
        self.onDone = onDone
        transcript = ""
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.taskHint = .dictation
            // Apple's server recognizer is far better in a noisy gym; it falls back to on-device when offline.
            req.requiresOnDeviceRecognition = false
            req.addsPunctuation = false
            let base = ["warm-up", "warm-up sets", "work sets", "sets", "reps", "pounds", "kilos", "light day", "undo",
                        "bench press", "seated cable row", "cable row", "lat pulldown", "deadlift", "squat", "leg press",
                        "tricep pushdown", "tricep extension", "bicep curls", "hammer curls", "lateral raises", "shoulder press",
                        "incline dumbbell press", "Romanian deadlift", "face pulls", "pull-ups", "chin-ups", "dumbbell row"]
            req.contextualStrings = Array((hints + base).prefix(100))
            request = req

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            // A 0 Hz / 0-channel format (no mic route) makes installTap raise an exception.
            guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.noInput }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format,
                             block: Self.makeTap(req) { [weak self] rms in Task { @MainActor in self?.level = min(1, rms * 12) } })
            engine.prepare()
            try engine.start()
            state = .listening
            armSilence(seconds: 8, countdown: false)   // nothing said at all: give up after 8 s

            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in
                    guard let self, self.isListening else { return }
                    if let text {
                        self.transcript = text
                        if isFinal { self.stop(send: true); return }
                        self.armSilence(seconds: Self.pause, countdown: true)
                    }
                    if failed, self.isListening { self.stop(send: true) }
                }
            }
        } catch {
            stop(send: false)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            state = .unavailable
        }
    }

    func stop(send: Bool) {
        guard isListening || engine.isRunning else { return }
        silence?.cancel()
        sendAt = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil
        state = .idle
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let done = onDone
        onDone = nil
        if send, !text.isEmpty { done?(text) }
    }

    private func armSilence(seconds: Double, countdown: Bool) {
        silence?.cancel()
        sendAt = countdown ? Date.now.addingTimeInterval(seconds) : nil
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop(send: true)
        }
    }

    private func authorize() async -> Bool {
        guard await Self.speechAuthorized() else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private enum VoiceError: Error { case noInput }

    /// Built outside the main actor: the speech callback arrives on a background queue.
    nonisolated private static func speechAuthorized() async -> Bool {
        await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
    }

    /// Built outside the main actor: the tap runs on the audio render thread.
    nonisolated private static func makeTap(_ req: SFSpeechAudioBufferRecognitionRequest,
                                            level: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            req.append(buffer)
            let n = Int(buffer.frameLength)
            guard n > 0, let ch = buffer.floatChannelData?[0] else { return }
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            level((sum / Float(n)).squareRoot())
        }
    }
}
