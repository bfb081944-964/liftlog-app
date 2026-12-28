import Foundation

/// Things said mid-workout that the phone handles itself, in every mode (instant, free, offline).
extension LiftStore {
    /// The last set logged in the workout that's running now (by time, so editing an older set doesn't change it).
    var lastSetNow: SetEntry? { active?.sortedEntries.last }

    /// The exercise being done now: the one picked for a voice fix, else the last one logged in this workout.
    /// Nothing when no workout is running, so the first words of a new session never go to yesterday's exercise.
    var currentExercise: String? { focus ?? lastSetNow?.exercise }

    /// "135 for 7" or "warm up 45 for 10" with no exercise named means the current exercise.
    /// Left alone (so it's asked about) when it's a correction, a question, or a weight far from what they're lifting.
    func withCurrentExercise(_ text: String) -> String {
        let low = text.lowercased()
        guard let ex = currentExercise, !Self.isQuestion(text),
              !RX.test("^\\s*(?:(change|make (it|that|this)|actually|instead|fix|edit|update|that was|it was)\\b|no[, ]|not )", low),
              RX.test("\\d", OfflineParser.digits(" " + OfflineParser.normalize(low) + " ")) else { return text }
        let items = OfflineParser.parse(text, defaultUnit: unit) { [weak self] raw in
            guard let r = self?.resolve(raw), r.known else { return nil }
            return r.name
        }
        if items.contains(where: { $0.exercise != nil }) { return text }
        // "135 for 7" right after pushdowns at 60 is more likely a different lift: don't guess.
        if let w = items.compactMap(\.weight).first, w > 0,
           let last = active?.sortedEntries.last(where: { $0.exercise == ex && ($0.weight ?? 0) > 0 && !$0.isWarmup })?.weight,
           w > last * 1.6 || w < last * 0.5 {
            return text
        }
        return ex + " " + text
    }

    /// "undo", "same again", "another set 9 reps", "9 reps": handled here so they're instant in smart mode too.
    func quickVoice(_ text: String) -> String? {
        let low = OfflineParser.digits(" " + OfflineParser.normalize(text).lowercased() + " ")
            .trimmingCharacters(in: .whitespaces)
        if RX.test("^(undo|undo that|scratch that|delete that)[.!]?$", low) { return offlineReply(text) }
        // The rest repeat the last set of this workout. Not during "Fix by voice" (then "9 reps" is a fix, for the AI),
        // and not with no workout running (nothing to repeat yet).
        guard focus == nil, let e = lastSetNow else { return nil }
        var reps = e.reps
        if RX.test("^(another( one| set)?|one more( set)?|same (again|as before|set)|again|repeat( that)?|do it again)[.!]?$", low) {
            // same as the last set
        } else if let m = RX.match("^(?:(?:another|one more|same weight|same)(?: set)?\\s*(?:of|with|for|at)?\\s*)?(\\d+)\\s*(?:reps?|times)[.!]?$", low),
                  let n = Int(m[1]), !e.isCardio {
            reps = n
        } else {
            return nil
        }
        // A work set unless they say "warm-up": "another one" after a warm-up is usually the first work set.
        var it = LoggedItem(exercise: e.exercise, isWarmup: false, sets: 1, reps: reps, weight: e.weight, unit: e.unit)
        it.exactName = true
        it.minutes = e.minutes; it.distance = e.distance; it.distanceUnit = e.distanceUnit
        _ = add([it], raw: text)
        guard let n = lastTouched.flatMap({ entry($0) }) else { return "Saved." }
        return "✓ \(n.exercise): " + (n.isWarmup ? "warm-up " : "") + Self.setText(n) + "."
    }
}
