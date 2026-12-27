import Foundation

/// Numbers for the Progress dashboard and report. Weeks start on Monday, like the web version.
extension LiftStore {
    static var weekCal: Calendar { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.timeZone = .current; return c }
    static func weekStart(_ d: Date) -> Date { weekCal.dateInterval(of: .weekOfYear, for: d)?.start ?? d }

    /// Workouts with at least one set, oldest first (includes the one in progress).
    func loggedWorkouts() -> [Workout] { workouts().filter { !($0.entries ?? []).isEmpty }.sorted { $0.start < $1.start } }

    struct Beat { var n = 0; var b = 0 }

    /// The last regular session of an exercise before this workout started.
    func prevBefore(_ ex: String, _ w: Workout) -> Session? {
        let t0 = w.sortedEntries.first?.date ?? w.start
        return sessions(ex).filter { $0.workout.id != w.id && !$0.isLight && $0.date < t0 }.last
    }

    /// How many exercises in this workout had a last time to beat, and how many were beaten.
    func beat(_ w: Workout) -> Beat {
        var o = Beat()
        guard !w.isLight else { return o }
        let es = w.sortedEntries
        var seen: [String] = []
        for e in es where !seen.contains(e.exercise) { seen.append(e.exercise) }
        for ex in seen {
            guard let p = prevBefore(ex, w) else { continue }
            o.n += 1
            let work = es.filter { $0.exercise == ex && !$0.isWarmup }
            if !work.isEmpty, Progress.compare(work, p.entries).hasPrefix("+") { o.b += 1 }
        }
        return o
    }

    struct Best: Identifiable { var id: String { exercise }; let exercise: String; let date: Date; let text: String }

    /// Latest new best per exercise: heavier top set, or more reps at the same weight; for cardio, further or faster.
    func bests() -> [Best] {
        var out: [Best] = []
        for ex in knownNames {
            var best: (Double, Double)? = nil
            var latest: Best? = nil
            for s in sessions(ex) where !s.isLight {
                let k: (Double, Double)
                if Progress.isCardio(s.entries) {
                    let t = Progress.cardio(s.entries)
                    k = (t.dist, t.dist > 0 ? -t.min : t.min)
                } else {
                    let t = Progress.top(s.entries, in: unit)
                    k = (t.weight, Double(t.maxReps ?? 0))
                }
                if let b = best {
                    if k.0 > b.0 || (k.0 == b.0 && k.1 > b.1) {
                        latest = Best(exercise: ex, date: s.date, text: Progress.beatText(s.entries)); best = k
                    }
                } else { best = k }
            }
            if let l = latest { out.append(l) }
        }
        return out.sorted { $0.date > $1.date }
    }

    /// Weeks in a row at the weekly goal. This week counts once the goal is hit.
    func streak(goal: Int) -> Int {
        // Training days, so a morning run and an evening lift count as one day, the same as History.
        var days: [Date: Set<Date>] = [:]
        for w in loggedWorkouts() { days[Self.weekStart(w.start), default: []].insert(Calendar.current.startOfDay(for: w.start)) }
        let count = days.mapValues(\.count)
        var wk = Self.weekStart(.now), n = 0
        func prev(_ d: Date) -> Date { Self.weekStart(d.addingTimeInterval(-3600)) }
        if (count[wk] ?? 0) < goal { wk = prev(wk) }
        while (count[wk] ?? 0) >= goal { n += 1; wk = prev(wk) }
        return n
    }

    struct GroupCount: Identifiable { let group: MuscleGroup; let sets: Int; var id: String { group.rawValue } }

    struct Stats {
        /// Training days (not sessions): two workouts on one day count once, everywhere in the app.
        var workouts = 0, sets = 0, cardioSessions = 0
        var groups: [GroupCount] = []
        var cardio = Progress.Cardio(min: 0, dist: 0, unit: "km")
        var beat = Beat()
        var time: TimeInterval = 0
    }

    func stats(from: Date, to: Date = .now.addingTimeInterval(1)) -> Stats {
        var s = Stats()
        let ws = loggedWorkouts().filter { $0.start >= from && $0.start < to }
        s.workouts = Set(ws.map { Calendar.current.startOfDay(for: $0.start) }).count
        var g: [MuscleGroup: Int] = [:]
        var all: [SetEntry] = []
        for w in ws {
            let es = w.sortedEntries
            all += es
            for e in es where !e.isWarmup && !e.isCardio {
                let grp = group(e.exercise)
                if grp == .cardio { continue }
                g[grp, default: 0] += e.setCount
            }
            if es.contains(where: { $0.isCardio }) { s.cardioSessions += 1 }
            let b = beat(w); s.beat.n += b.n; s.beat.b += b.b
            // Workouts logged in one go after the fact have no real time, so they don't add to training time.
            if !w.isQuickLog { s.time += w.duration }
        }
        s.groups = g.sorted { $0.value > $1.value }.map { GroupCount(group: $0.key, sets: $0.value) }
        s.sets = g.values.reduce(0, +)
        s.cardio = Progress.cardio(all)
        return s
    }

    static func hm(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded())
        return m < 60 ? "\(m) min" : "\(m / 60)h" + (m % 60 > 0 ? " \(m % 60)m" : "")
    }
}

extension Workout {
    /// How long the workout took: the clock from first to last set, but never less than the cardio
    /// minutes logged in it ("bike, 30 minutes" said in one go is a 30 minute workout, not 1 minute).
    var duration: TimeInterval {
        let clock = max(0, (end ?? lastActivity).timeIntervalSince(start))
        let cardio = (entries ?? []).filter(\.isCardio).reduce(0.0) { $0 + ($1.minutes ?? 0) * 60 }
        return max(clock, cardio)
    }
    /// Under 2 minutes means it was logged in one go, so the time says nothing about the workout.
    var isQuickLog: Bool { duration < 120 }
    /// "45 min", or "1 set logged" when it was logged in one go.
    var minutesText: String {
        if isQuickLog {
            let n = (entries ?? []).reduce(0) { $0 + $1.setCount }
            return n == 1 ? "1 set logged" : "\(n) sets logged"
        }
        return "\(Int((duration / 60).rounded())) min"
    }
}
