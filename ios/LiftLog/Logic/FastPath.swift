import Foundation

/// Logs plain, clear sets on the phone without asking the AI: instant, works offline, costs nothing.
/// Anything unclear (questions, corrections, unknown exercises, leftover numbers) still goes to the AI.
extension LiftStore {
    /// Words that mean this isn't a plain new set.
    static let notPlain = "\\b(what|how|when|why|which|did|should|could|show|tell|compare|last time|change|make (it|that|this)|actually|instead|delete|remove|undo|fix|wrong|not|no|was|were|rename|merge|same as|light|finish|start|stop|done|another|again|more|plus|but|except|each side|per side|drop ?set|superset|failure)\\b"

    /// True when the person is asking something rather than logging (these go to the smart coach).
    nonisolated static func isQuestion(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("?") || RX.test("^\\s*(what|how|when|why|which|did i|do i|have i|should|could|can you|show|tell|compare|remind|give me|plan|suggest)\\b", t)
            || RX.test("\\blast time\\b|\\bnext time\\b", t)
    }

    /// Returns the reply if the sets were logged here, or nil to let the AI handle it.
    func fastLog(_ text: String) -> String? {
        let low = text.lowercased()
        guard focus == nil, text.count <= 90, RX.test("\\d", OfflineParser.digits(" " + OfflineParser.normalize(low) + " ")), !RX.test(Self.notPlain, low), !Self.isQuestion(text) else { return nil }
        let items = OfflineParser.parse(text, defaultUnit: unit) { [weak self] raw in
            guard let r = self?.resolve(raw), r.known else { return nil }
            return r.name
        }
        // Every piece must be a known exercise with a clear amount: reps, or minutes / distance for cardio.
        guard !items.isEmpty, items.allSatisfy({ $0.exercise != nil && ($0.reps != nil || $0.minutes != nil || $0.distance != nil) }) else { return nil }
        // "lateral raises 8 x 12" with no weight said, on a lift you do with weight: 8 lb or 8 sets? Let the AI decide.
        // Same for reps alone ("bench press 9 reps"): bodyweight, or the weight they forgot to say? Ask the AI.
        for it in items where it.weight == nil && it.minutes == nil && it.distance == nil {
            if let ex = it.exercise, sessions(ex).contains(where: { s in s.entries.contains { ($0.weight ?? 0) > 0 } }) { return nil }
        }
        // Every number said must have been used, so nothing is silently dropped.
        guard Self.usesEveryNumber(text, items) else { return nil }
        if items.contains(where: { Self.rangeProblem($0) != nil }) { return nil }
        let results = add(items, raw: text)
        guard !results.isEmpty else { return nil }
        return "Saved."   // the assistant turns this into "✓ Bench press: 155 lb × 6." per exercise
    }

    /// True when every number said ended up in a logged item, so nothing was silently dropped or misread.
    nonisolated static func usesEveryNumber(_ text: String, _ items: [LoggedItem]) -> Bool {
        let t = OfflineParser.digits(" " + OfflineParser.normalize(text).lowercased().replacingOccurrences(of: "-", with: " ") + " ")
        let said = RX.all("\\d+(?:\\.\\d+)?", t).count
        let used = items.reduce(0) { n, it in
            n + [it.sets != nil && !it.guessedSets, it.reps != nil, it.weight != nil, it.setNumber != nil, it.minutes != nil, it.distance != nil].filter { $0 }.count
        }
        return said <= used
    }
}
