import Foundation
import Speech

/// A speech model for gym talk, built once on the phone and given to Apple's dictation engine (iOS 26+).
/// It teaches the recognizer how sets are said ("bench 135 for 8 reps", "warm-up set", "3 sets of 10 at 225",
/// "treadmill 20 minutes 3 kilometers"), using every exercise in the library, so "10 reps warm-up set"
/// isn't heard as "10 wraps walnut set".
enum GymLanguageModel {
    /// Bump when the phrases change, so phones rebuild the model.
    static let version = "1"

    private static func folder(_ locale: Locale) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GymSpeech-" + locale.identifier(.bcp47), isDirectory: true)
    }
    private static func key(_ locale: Locale) -> String { "gymSpeechModel-" + locale.identifier(.bcp47) }

    static func configuration(_ locale: Locale) -> SFSpeechLanguageModel.Configuration {
        let dir = folder(locale)
        return SFSpeechLanguageModel.Configuration(languageModel: dir.appendingPathComponent("lm"),
                                                   vocabulary: dir.appendingPathComponent("vocab"))
    }

    /// True once the model for this language is built on this phone.
    static func isReady(_ locale: Locale) -> Bool { UserDefaults.standard.string(forKey: key(locale)) == version }

    /// Builds the model (a few seconds, once per version). Errors are ignored: dictation then works as before.
    static func prepare(_ locale: Locale) async {
        guard !isReady(locale) else { return }
        do {
            let dir = folder(locale)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("training.bin")
            try await trainingData(locale).export(to: file)
            try await SFSpeechLanguageModel.prepareCustomLanguageModel(for: file, clientIdentifier: "GymTalk",
                                                                       configuration: configuration(locale))
            UserDefaults.standard.set(version, forKey: key(locale))
        } catch {}
    }

    // MARK: What gets said in a gym

    /// Lifts, as people say them: every library name plus its two most common spoken forms.
    private static var lifts: [String] {
        var out: [String] = []
        var seen = Set<String>()
        for e in Exercises.catalog.exercises where !Exercises.cardioLibrary.contains(e.name) {
            for n in [e.name] + e.aliases.prefix(2) {
                let low = n.lowercased()
                if seen.insert(low).inserted { out.append(low) }
            }
        }
        return out
    }

    private static var cardio: [String] {
        var out: [String] = []
        for e in Exercises.catalog.exercises where Exercises.cardioLibrary.contains(e.name) {
            out.append(e.name.lowercased()); out.append(contentsOf: e.aliases.prefix(3).map { $0.lowercased() })
        }
        return out
    }

    private static func trainingData(_ locale: Locale) -> SFCustomLanguageModelData {
        let weights = (1...80).map { String($0 * 5) } + ["2.5", "7.5", "12.5", "17.5", "22.5", "27.5", "32.5", "37.5", "42.5", "47.5", "52.5", "62.5", "72.5"]
        let reps = (1...30).map(String.init)
        let sets = (1...8).map(String.init)
        let minutes = (1...90).map(String.init)
        let distance = (1...20).map(String.init) + ["1.5", "2.5", "3.5", "4.5", "5.5", "0.5"]
        let commands = [
            "warm up set", "warm up sets", "work set", "work sets", "same again", "another set", "one more set",
            "undo", "undo that", "scratch that", "delete that", "that was a warm up", "that was a work set",
            "the last set was a warm up", "the first set was a warm up", "light day", "start workout",
            "finish workout", "I'm done", "I'm not done", "keep going", "what did I do last time",
            "what should I do today", "what muscle groups did I not train this week", "bar only", "empty bar",
            "each side", "per side", "bodyweight", "to failure", "drop set", "superset", "rest pause",
        ]
        return SFCustomLanguageModelData(locale: locale, identifier: "GymTalk.gym", version: version) {
            SFCustomLanguageModelData.PhraseCountsFromTemplates(classes: [
                "lift": lifts, "cardio": cardio, "w": weights, "r": reps, "s": sets, "m": minutes, "d": distance,
                "cmd": commands, "side": ["one arm", "single arm", "one leg", "single leg"],
            ]) {
                // Sets, the way people actually say them between sets.
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> pounds for <r> reps", count: 20_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> for <r>", count: 20_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> for <r> reps", count: 15_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> pounds <r> reps", count: 10_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <r> reps at <w>", count: 8_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> by <r>", count: 5_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> kilos for <r> reps", count: 6_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <s> sets of <r> at <w>", count: 10_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <s> sets of <r> reps at <w> pounds", count: 6_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> set <s> <w> for <r>", count: 4_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<side> <lift> <w> for <r>", count: 2_000)
                // Warm-up vs work sets.
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> warm up set <w> for <r> reps", count: 10_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <w> pounds <r> reps warm up set", count: 8_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("warm up <lift> <w> for <r>", count: 6_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("warm up <w> for <r>", count: 4_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("work set <w> for <r>", count: 3_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> work set <w> for <r> reps", count: 4_000)
                // Short follow-ups during an exercise.
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<w> for <r>", count: 8_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<w> pounds <r> reps", count: 5_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<r> reps", count: 5_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("another set <r> reps", count: 3_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("make it <r> reps", count: 2_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("that was <w> not <w>", count: 2_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<lift> <s> plates for <r>", count: 3_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<cmd>", count: 15_000)
                // Cardio.
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<cardio> <m> minutes", count: 8_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<cardio> <m> minutes <d> kilometers", count: 6_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<cardio> <d> miles in <m> minutes", count: 4_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<cardio> <d> kilometers", count: 3_000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<cardio> <m> minutes level <s>", count: 2_000)
            }
        }
    }
}
