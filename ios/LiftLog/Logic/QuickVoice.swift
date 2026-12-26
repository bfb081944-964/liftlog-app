import Foundation

/// Things said mid-workout that the phone handles itself, in every mode (instant, free, offline).
extension LiftStore {
    /// The exercise being done now: the one picked for a voice fix, else the last one logged in this workout.
    var currentExercise: String? { focus ?? active?.sortedEntries.last?.exercise }

    /// "135 for 7" or "warm up 45 for 10" with no exercise named means the current exercise.
    func withCurrentExercise(_ text: String) -> String {
        guard let ex = currentExercise, !Self.isQuestion(text),
              RX.test("\\d", OfflineParser.digits(" " + OfflineParser.normalize(text).lowercased() + " ")) else { return text }
        let named = OfflineParser.parse(text, defaultUnit: unit) { [weak self] raw in
            guard let r = self?.resolve(raw), r.known else { return nil }
            return r.name
        }.contains { $0.exercise != nil }
        return named ? text : ex + " " + text
    }

    /// "undo", "same again", "another set 9 reps", "9 reps": handled here so they're instant in smart mode too.
    func quickVoice(_ text: String) -> String? {
        let low = OfflineParser.digits(" " + OfflineParser.normalize(text).lowercased() + " ")
            .trimmingCharacters(in: .whitespaces)
        if RX.test("^(undo|undo that|scratch that|delete that)[.!]?$", low) { return offlineReply(text) }
        if RX.test("^(another( one| set)?|one more( set)?|same (again|as before|set)|again|repeat( that)?|do it again)[.!]?$", low) {
            return offlineReply(text)
        }
        // Reps only, mid-exercise: same weight as the last set, new reps.
        if let m = RX.match("^(?:(?:another|one more|same weight|same)(?: set)?\\s*(?:of|with|for|at)?\\s*)?(\\d+)\\s*(?:reps?|times)[.!]?$", low),
           let reps = Int(m[1]), let id = latestID(), let e = entry(id), !e.isCardio {
            var it = LoggedItem(exercise: e.exercise, isWarmup: e.isWarmup, sets: 1, reps: reps, weight: e.weight, unit: e.unit)
            it.exactName = true
            _ = add([it], raw: text)
            guard let n = lastTouched.flatMap({ entry($0) }) else { return "Saved." }
            return "✓ \(n.exercise): " + (n.isWarmup ? "warm-up " : "") + Self.setText(n) + "."
        }
        return nil
    }
}
