import AVFoundation
import Foundation

/// Reads replies out loud so you don't have to look at the phone between sets.
/// Default: only when headphones are connected (nobody wants the gym to hear their bench numbers).
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    enum Mode: String, CaseIterable, Identifiable {
        case headphones, always, off
        var id: String { rawValue }
        var label: String { switch self { case .headphones: "With headphones"; case .always: "Always"; case .off: "Off" } }
    }
    static var mode: Mode { Mode(rawValue: UserDefaults.standard.string(forKey: "speakReplies") ?? "") ?? .headphones }

    private let synth = AVSpeechSynthesizer()
    private override init() { super.init(); synth.delegate = self }

    static var headphonesConnected: Bool {
        let outs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        return outs.contains { [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .carAudio].contains($0) }
    }

    /// force: the person asked by Siri, so always answer out loud.
    func say(_ text: String, force: Bool = false) {
        let m = Self.mode
        guard force || m == .always || (m == .headphones && Self.headphonesConnected) else { return }
        let line = Self.speakable(text)
        guard !line.isEmpty else { return }
        // Never switch the audio over while the mic is listening. An instant reply can arrive a moment before
        // the mic has fully let go: wait for it (up to ~2 s) instead of silently saying nothing.
        if VoiceInput.micActive {
            Task { @MainActor in
                for _ in 0..<10 {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    if !VoiceInput.micActive { self.speakNow(line); return }
                }
            }
            return
        }
        speakNow(line)
    }

    private func speakNow(_ line: String) {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? s.setActive(true)
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: line)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        // Replies are English: use an English voice even when the phone is set to another language.
        if Locale.current.language.languageCode?.identifier != "en" { u.voice = AVSpeechSynthesisVoice(language: "en-US") }
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        // Give the music its full volume back, unless the mic has started listening since.
        Task { @MainActor in
            guard !VoiceInput.micActive else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// "✓ Bench press: 155 × 6 lb." -> "Bench press: 155 pounds for 6."
    static func speakable(_ raw: String) -> String {
        var t = raw
        for sym in ["✓", "▲", "💪", "→"] { t = t.replacingOccurrences(of: sym, with: sym == "→" ? " to " : "") }
        let rules: [(String, String)] = [
            (#"(\d+(?:\.\d+)?) lb × (\d+)"#, "$1 pounds for $2"), (#"(\d+(?:\.\d+)?) kg × (\d+)"#, "$1 kilos for $2"),
            (#"(\d+(?:\.\d+)?) × (\d+) lb"#, "$1 pounds for $2"), (#"(\d+(?:\.\d+)?) × (\d+) kg"#, "$1 kilos for $2"),
            (#"(\d+(?:\.\d+)?) × (\d+)"#, "$1 for $2"), (#"\bkm/h\b"#, "kilometres an hour"), (#"\bmi/h\b"#, "miles an hour"),
            (#"\blb\b"#, "pounds"), (#"\bkg\b"#, "kilos"), (#"\bkm\b"#, "kilometres"), (#"\bmin\b"#, "minutes"), ("·", ","),
        ]
        for (p, r) in rules { t = t.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        return t.replacingOccurrences(of: "\n", with: ". ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
