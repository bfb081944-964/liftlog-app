import Foundation

/// Which muscle groups have been worked in a period, and what to do for the ones that haven't.
extension LiftStore {
    static let coverageGroups: [MuscleGroup] = [.chest, .back, .shoulders, .arms, .legs, .core, .cardio]

    struct GroupCoverage: Identifiable {
        let group: MuscleGroup
        let sets: Int
        let last: Date?
        let exercises: [String]
        var id: String { group.rawValue }
        var done: Bool { sets > 0 }
    }

    /// Which group a set counts for: timed work on a strength exercise (a plank) keeps its group; other timed work is cardio.
    func bucket(_ e: SetEntry) -> MuscleGroup {
        let g = group(e.exercise)
        return e.isCardio && (g == .other || g == .cardio) ? .cardio : (g == .other && e.isCardio ? .cardio : g)
    }

    /// Work sets (warm-ups don't count) per group since `from`.
    func coverage(since start: Date? = nil) -> [GroupCoverage] {
        let from = start ?? Self.weekStart(.now)
        let es = allEntries().filter { !$0.isWarmup && ($0.workout?.start ?? .distantPast) >= from }
        return Self.coverageGroups.map { g in
            let mine = es.filter { bucket($0) == g }
            var names: [String] = []
            for e in mine.sorted(by: { ($0.workout?.start ?? .distantPast) < ($1.workout?.start ?? .distantPast) }) where !names.contains(e.exercise) {
                names.append(e.exercise)
            }
            return GroupCoverage(group: g, sets: mine.reduce(0) { $0 + $1.setCount },
                                 last: mine.compactMap { $0.workout?.start }.max(), exercises: names)
        }
    }

    /// Exercises to suggest for a group: the person's own first, then standard ones from the library.
    func suggestions(for g: MuscleGroup, limit: Int = 8) -> [String] {
        let cardioNames = g == .cardio ? Set(allEntries().filter(\.isCardio).map(\.exercise)) : []
        var out = knownNames.filter { n in g == .cardio ? cardioNames.contains(n) : group(n) == g }
        if g != .cardio {
            for e in Exercises.catalog.exercises where e.group == g.rawValue && !out.contains(e.name) { out.append(e.name) }
        } else {
            for n in ["Treadmill", "Stationary bike", "Rowing machine", "Elliptical", "Stair climber"] where !out.contains(n) { out.append(n) }
        }
        return Array(out.prefix(limit))
    }

    private func weekday(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "en_US"))) }

    /// Spoken/written answer: what's been trained and what's missing.
    func coverageAnswer(since from: Date, label: String) -> String {
        let c = coverage(since: from)
        let done = c.filter(\.done)
        let missing = c.filter { !$0.done }
        if done.isEmpty { return "Nothing logged \(label) yet, so every muscle group is still open. Chest, back or legs are a good place to start." }
        var s = "Trained \(label): " + done.map { g in g.group.title.lowercased() + (g.last.map { " (\(weekday($0)))" } ?? "") }.joined(separator: ", ") + "."
        if missing.isEmpty { return s + " You've hit every group. Nice work." }
        s += " Not yet: " + missing.map { $0.group.title.lowercased() }.joined(separator: ", ") + "."
        if let first = missing.first(where: { $0.group != .cardio }) ?? missing.first {
            let ideas = suggestions(for: first.group, limit: 2)
            if !ideas.isEmpty { s += " For \(first.group.title.lowercased()), try " + ideas.joined(separator: " or ").lowercased() + "." }
        }
        return s
    }

    /// "What muscle groups haven't I trained this week?" answered on the phone: instant, free, works offline.
    func voiceCoverage(_ text: String) -> String? {
        let low = text.lowercased()
        // A set is never a question: "muscle ups twenty reps", "bench 135 for 8, didn't hit 9 this week".
        let numbered = OfflineParser.digits(low)
        if RX.test("\\d+\\s*(reps?|sets?|lbs?|pounds?|kgs?|kilos?|x|for|by)\\b|\\b(at|for)\\s*\\d", numbered),
           !RX.test("\\b(7|seven|14) days\\b", low) { return nil }
        if RX.test("\\bmuscle[- ]?ups?\\b", low) { return nil }
        let asksGroups = RX.test("\\b(muscles?( groups?)?|body ?parts?|groups?)\\b", low)
        let asksMissing = RX.test("\\b(not|\\w+n'?t|missed|missing|skipped|skipping|left|still|need|should|which|what)\\b", low)
        let whatToTrain = RX.test("\\bwhat should i (train|work|hit|do)\\b", low)
        // "What haven't I trained this week?" without the word "muscle". Needs a time word, so "I didn't hit 10 reps" still logs.
        let plain = RX.test("(haven'?t|have not|didn'?t|did not)( i)? (trained|worked|hit|done|exercised)", low)
            && RX.test("(this week|last week|past week|lately|yet|7 days|seven days)", low)
        guard (asksGroups && asksMissing) || plain || whatToTrain else { return nil }
        if whatToTrain && !asksGroups {
            return coverageAnswer(since: Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now, label: "in the last 7 days")
        }
        if RX.test("(last|past) (7|seven) days|past week", low) {
            return coverageAnswer(since: Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now, label: "in the last 7 days")
        }
        if RX.test("last week", low) {
            let thisMon = Self.weekStart(.now)
            let lastMon = Calendar.current.date(byAdding: .day, value: -7, to: thisMon) ?? thisMon
            let c = coverage(since: lastMon).map { g -> GroupCoverage in
                // Only last week's sets: drop anything from this week.
                let es = allEntries().filter { !$0.isWarmup && ($0.workout?.start ?? .distantPast) >= lastMon && ($0.workout?.start ?? .distantPast) < thisMon }
                let mine = es.filter { bucket($0) == g.group }
                return GroupCoverage(group: g.group, sets: mine.reduce(0) { $0 + $1.setCount }, last: mine.compactMap { $0.workout?.start }.max(), exercises: [])
            }
            let done = c.filter(\.done).map { $0.group.title.lowercased() }
            let missing = c.filter { !$0.done }.map { $0.group.title.lowercased() }
            if done.isEmpty { return "Nothing was logged last week." }
            return "Last week you trained " + done.joined(separator: ", ") + "." + (missing.isEmpty ? " Every group." : " You missed " + missing.joined(separator: ", ") + ".")
        }
        return coverageAnswer(since: Self.weekStart(.now), label: "this week")
    }

    /// Exercise names, most recently used first (for the mic's vocabulary).
    func recentNames(_ limit: Int) -> [String] {
        var out: [String] = []
        for e in allEntries().sorted(by: { ($0.workout?.start ?? .distantPast) > ($1.workout?.start ?? .distantPast) }) where !out.contains(e.exercise) {
            out.append(e.exercise)
            if out.count == limit { break }
        }
        return out
    }

    /// For the AI coach's get_muscle_coverage tool.
    func coverageTool(_ period: String?) -> [String: Any] {
        let from: Date
        switch period {
        case "last_7_days": from = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        case "last_14_days": from = Calendar.current.date(byAdding: .day, value: -14, to: .now) ?? .now
        default: from = Self.weekStart(.now)
        }
        let c = coverage(since: from)
        return [
            "since": day(from),
            "trained": c.filter(\.done).map { g in
                ["group": g.group.rawValue, "work_sets": g.sets, "last_day": g.last.map { day($0) } ?? "", "exercises": g.exercises] as [String: Any]
            },
            "not_trained": c.filter { !$0.done }.map { g in
                ["group": g.group.rawValue, "suggested_exercises": suggestions(for: g.group, limit: 4)] as [String: Any]
            },
        ]
    }
}
