import AVFoundation
import Foundation
import Speech

/// iOS 26+: Apple's newer dictation engine (DictationTranscriber, the same family as keyboard dictation).
/// VoiceInput uses it when it's ready on this phone and falls back to SFSpeechRecognizer otherwise.
@available(iOS 26.0, *)
final class ModernDictation {
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private(set) var format: AVAudioFormat?
    /// Where the audio thread sends sound. Safe to use from any thread, even after finish().
    var sink: AsyncStream<AnalyzerInput>.Continuation? { input }

    private static func locale() async -> Locale? {
        let supported = await DictationTranscriber.supportedLocales
        let want = Locale.current.language.languageCode?.identifier == "en" ? Locale.current : Locale(identifier: "en-US")
        return supported.first { $0.identifier(.bcp47) == want.identifier(.bcp47) }
            ?? supported.first { $0.language.languageCode == want.language.languageCode && $0.region == want.region }
            ?? supported.first { $0.language.languageCode == want.language.languageCode }
    }

    private static func makeTranscriber(_ locale: Locale) -> DictationTranscriber {
        let preset = DictationTranscriber.Preset.progressiveLongDictation
        // Our gym speech model, once it's built on this phone: sets, reps, warm-ups, every library exercise, cardio.
        let hints: Set<DictationTranscriber.ContentHint> = GymLanguageModel.isReady(locale)
            ? preset.contentHints.union([.customizedLanguage(modelConfiguration: GymLanguageModel.configuration(locale))])
            : preset.contentHints
        return DictationTranscriber(locale: locale, contentHints: hints,
                                    transcriptionOptions: preset.transcriptionOptions,
                                    reportingOptions: preset.reportingOptions,
                                    attributeOptions: preset.attributeOptions)
    }

    /// Downloads the speech model in the background (once), so the first tap of the mic isn't slow.
    static func installInBackground() {
        Task.detached(priority: .utility) {
            guard let loc = await locale() else { return }
            let tr = makeTranscriber(loc)
            if let req = try? await AssetInventory.assetInstallationRequest(supporting: [tr]) {
                try? await req.downloadAndInstall()
            }
            // Then build the gym speech model (once per version); used from the next listen on.
            await GymLanguageModel.prepare(loc)
        }
    }

    /// Starts the engine. Returns false when it isn't ready on this phone yet; the caller then uses the old engine.
    func start(words: [String], onText: @escaping @MainActor (String) -> Void) async -> Bool {
        guard let loc = await Self.locale() else { return false }
        let tr = Self.makeTranscriber(loc)
        // Only use it once the model is on the phone; never make someone wait for a download mid-set.
        guard await AssetInventory.status(forModules: [tr]) == .installed else { Self.installInBackground(); return false }
        guard let fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [tr]) else { return false }
        let an = SpeechAnalyzer(modules: [tr])
        // Gym words and your own exercise names, so "seated cable row" isn't heard as "steak wrap".
        if !words.isEmpty {
            let ctx = AnalysisContext()
            ctx.contextualStrings = [.general: Array(words.prefix(100))]
            try? await an.setContext(ctx)
        }
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        do { try await an.start(inputSequence: stream) } catch { cont.finish(); return false }
        analyzer = an; input = cont; format = fmt
        resultsTask = Task {
            // Finalized text stays; the latest preliminary text replaces the previous one.
            var finalized = ""
            func join(_ a: String, _ b: String) -> String {
                let b = b.trimmingCharacters(in: .whitespaces)
                return a.isEmpty ? b : (b.isEmpty ? a : a + " " + b)
            }
            do {
                for try await r in tr.results {
                    let t = String(r.text.characters)
                    if r.isFinal { finalized = join(finalized, t); await onText(finalized) }
                    else { await onText(join(finalized, t)) }
                }
            } catch {}
        }
        return true
    }

    func finish() {
        input?.finish(); input = nil
        let an = analyzer; analyzer = nil
        let results = resultsTask; resultsTask = nil
        // Finish this listen fully, so old ones don't pile up and slow the engine down over a workout.
        Task {
            try? await an?.finalizeAndFinishThroughEndOfInput()
            try? await Task.sleep(for: .seconds(2))
            results?.cancel()
        }
    }
}
