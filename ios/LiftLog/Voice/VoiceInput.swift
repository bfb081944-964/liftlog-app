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

    /// Exercise names are English, so recognition is English even when the phone is set to another language.
    private let recognizer = SFSpeechRecognizer(locale: Locale.current.language.languageCode?.identifier == "en" ? Locale.current : Locale(identifier: "en-US")) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    /// A fresh audio engine for every listen: one reused all workout goes stale after the audio route changes
    /// (music, spoken replies, headphones), and recognition gets worse and worse.
    private var engine = AVAudioEngine()
    /// True while the mic is on, so a spoken reply finishing can't switch the audio off under it.
    static var micActive = false
    private var observers: [NSObjectProtocol] = []
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?
    private var onDone: ((String) -> Void)?
    /// iOS 26+ engine (ModernDictation) while it is in use; nil when the older engine is running.
    private var modern: AnyObject?

    init() {
        // Fetch the newer speech model in the background so it's ready by the first set.
        if #available(iOS 26.0, *) { ModernDictation.installInBackground() }
    }

    var isListening: Bool { state == .listening }
    /// Exercise names the person has logged; given to the recognizer as hints.
    var hints: [String] = []
    /// Which speech engine this app launch uses (nil = not decided yet). Fixed for the session.
    private static var useModern: Bool?

    /// Bumped on every start and stop. Anything from an older listen (a late result, a callback, a
    /// notification, a start that was still setting up) sees a different number and is ignored.
    private var listenID = 0
    /// True while start() is still setting up, so a second tap can't begin a second listen.
    private var starting = false
    /// When the current listen began; route changes right after starting are our own setup settling.
    private var startedAt = Date.distantPast

    /// Library exercise names, taking one from each group in turn (the library lists common ones first).
    private static let libraryWords: [String] = {
        var byGroup: [String: [String]] = [:]
        var order: [String] = []
        for e in Exercises.catalog.exercises where e.group != "other" {
            if byGroup[e.group] == nil { order.append(e.group) }
            byGroup[e.group, default: []].append(e.name)
        }
        var out: [String] = []
        var i = 0
        while out.count < 150, order.contains(where: { (byGroup[$0]?.count ?? 0) > i }) {
            for g in order { if let list = byGroup[g], i < list.count { out.append(list[i]) } }
            i += 1
        }
        return out
    }()

    func toggle(onDone: @escaping (String) -> Void) async {
        if isListening || starting { stop(send: true) } else { await start(onDone: onDone) }
    }

    func start(onDone: @escaping (String) -> Void) async {
        guard !starting, !isListening else { return }
        starting = true
        defer { starting = false }
        listenID += 1
        let id = listenID
        guard await authorize() else { state = .denied; return }
        guard id == listenID else { return }   // stopped while asking for permission
        guard let recognizer, recognizer.isAvailable else { state = .unavailable; return }
        self.onDone = onDone
        transcript = ""
        // Stop any reply being read out, so it doesn't fight the mic for the audio.
        Speaker.shared.stop()
        engine = AVAudioEngine()
        Self.micActive = true
        do {
            let session = AVAudioSession.sharedInstance()
            // No .allowBluetooth: that puts AirPods into phone-call mode, which stops music and records through the
            // low-quality call mic. Instead record with the iPhone's own mic, keep music playing (just quieter)
            // through Bluetooth headphones, and bring the volume back when listening stops.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let base = ["warm-up", "warm-up set", "warm-up sets", "work sets", "sets", "reps", "pounds", "kilos", "light day", "undo",
                        "bench press", "seated cable row", "cable row", "lat pulldown", "deadlift", "squat", "leg press",
                        "tricep pushdown", "tricep extension", "bicep curls", "hammer curls", "lateral raises", "shoulder press",
                        "incline dumbbell press", "Romanian deadlift", "face pulls", "pull-ups", "chin-ups", "dumbbell row"]
            // Gym words first so they're never crowded out by a long list of the person's own exercises.
            var seen = Set<String>()
            // Then the standard library, a few from each muscle group in turn, so a new user's first
            // "Romanian deadlift" or "incline dumbbell press" is in the mic's vocabulary too.
            let words = Array((base + hints + Self.libraryWords).filter { seen.insert($0.lowercased()).inserted }.prefix(100))

            // Prefer Apple's newer dictation engine (iOS 26+), the same family as keyboard dictation.
            // The choice is made once per app launch: if its model finishes downloading mid-workout,
            // the switch waits until next time, so recognition doesn't change in the middle of a session.
            if #available(iOS 26.0, *), Self.useModern != false {
                let ok = try await startModern(words, id: id)
                guard id == listenID else { teardown(); return }   // stopped while the engine was starting
                if ok { Self.useModern = true; began(id); return }
                if Self.useModern == nil { Self.useModern = false }
            }

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.taskHint = .dictation
            // Apple's server recognizer is far better in a noisy gym; it falls back to on-device when offline.
            req.requiresOnDeviceRecognition = false
            req.addsPunctuation = false
            req.contextualStrings = words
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
            began(id)

            task = recognizer.recognitionTask(with: req, resultHandler: Self.makeHandler { [weak self] text, isFinal, failed in
                guard let self, self.listenID == id, self.isListening else { return }   // a late result from an older listen
                if let text {
                    self.transcript = text
                    if isFinal { self.stop(send: true); return }
                    self.armSilence(seconds: Self.pause, countdown: true)
                }
                if failed { self.stop(send: true) }
            })
        } catch {
            teardown()
            state = .unavailable
        }
    }

    /// The mic is on: show it, watch for audio changes, and give up after 8 s if nothing is said.
    private func began(_ id: Int) {
        state = .listening
        startedAt = .now
        watch(id)
        armSilence(seconds: 8, countdown: false)
    }

    @available(iOS 26.0, *)
    private func startModern(_ words: [String], id: Int) async throws -> Bool {
        let m = ModernDictation()
        let started = await m.start(words: words, onText: { [weak self] text in
            guard let self, self.listenID == id else { return }   // final text from an older listen arrives late
            self.heard(text)
        })
        guard started, let fmt = m.format, let sink = m.sink else { m.finish(); return false }
        guard id == listenID else { m.finish(); return false }
        let input = engine.inputNode
        let inFmt = input.outputFormat(forBus: 0)
        guard inFmt.sampleRate > 0, inFmt.channelCount > 0, let conv = AVAudioConverter(from: inFmt, to: fmt) else { m.finish(); return false }
        modern = m
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inFmt,
                         block: Self.makeModernTap(conv, fmt, sink) { [weak self] rms in Task { @MainActor in self?.level = min(1, rms * 12) } })
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); m.finish(); modern = nil; return false }
        return true
    }

    /// New words from the iOS 26 engine.
    private func heard(_ text: String) {
        guard isListening, !text.isEmpty else { return }
        transcript = text
        armSilence(seconds: Self.pause, countdown: true)
    }

    /// If the audio changes under the mic (headphones, a call, Siri, another app), finish with what was heard
    /// instead of carrying on with a mic that has quietly stopped working. Changes in the first moment are
    /// our own switch from a spoken reply to recording settling down, so those are ignored.
    private func watch(_ id: Int) {
        unwatch()
        let nc = NotificationCenter.default
        let end: @Sendable (Notification) -> Void = { [weak self] note in
            Task { @MainActor in
                guard let self, self.listenID == id, self.isListening else { return }
                if note.name == .AVAudioEngineConfigurationChange, Date.now.timeIntervalSince(self.startedAt) < 1 { return }
                // Send only if a number was heard; a half sentence without one is just noise.
                self.stop(send: self.transcript.contains(where: \.isNumber))
            }
        }
        observers = [
            nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main, using: end),
            nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main, using: end),
            nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main, using: end),
        ]
    }

    private func unwatch() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }

    func stop(send: Bool) {
        listenID += 1   // anything from the listen being stopped (or still starting) is now ignored
        let wasListening = isListening
        teardown()
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let done = onDone
        onDone = nil
        if send, wasListening, !text.isEmpty { done?(text) }
    }

    /// Turns everything off, whatever stage it got to.
    private func teardown() {
        unwatch()
        silence?.cancel(); silence = nil
        if #available(iOS 26.0, *), let m = modern as? ModernDictation { m.finish() }
        modern = nil
        sendAt = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil
        if state == .listening { state = .idle }
        level = 0
        if Self.micActive {
            Self.micActive = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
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

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        let n = Int(buffer.frameLength)
        guard n > 0, let ch = buffer.floatChannelData?[0] else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        return (sum / Float(n)).squareRoot()
    }

    /// iOS 26 engine: convert the mic audio to the format the model wants, then feed it.
    @available(iOS 26.0, *)
    nonisolated private static func makeModernTap(_ conv: AVAudioConverter, _ fmt: AVAudioFormat, _ sink: AsyncStream<AnalyzerInput>.Continuation,
                                                  level: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            level(rms(buffer))
            let ratio = fmt.sampleRate / buffer.format.sampleRate
            let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
            guard let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: cap) else { return }
            var fed = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true; status.pointee = .haveData; return buffer
            }
            // Yielding after the listen has finished is a harmless no-op, so no shared state is touched here.
            if err == nil, out.frameLength > 0 { sink.yield(AnalyzerInput(buffer: out)) }
        }
    }

    /// Built outside the main actor: the speech result arrives on a background queue and is hopped to the main actor.
    nonisolated private static func makeHandler(_ handle: @escaping @Sendable @MainActor (String?, Bool, Bool) -> Void)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        return { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in handle(text, isFinal, failed) }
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
