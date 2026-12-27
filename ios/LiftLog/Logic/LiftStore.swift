import Foundation
import Observation
import SwiftData
import UIKit

/// All reads and writes of workouts go through here, so the UI, voice, Claude's
/// tools and the offline reader behave the same way, with undo for every change.
@MainActor
@Observable
final class LiftStore {
    let context: ModelContext
    /// Bumped after every change so derived views refresh.
    private(set) var revision = 0
    var lastTouched: UUID?
    private(set) var lastOps: [Op] = []
    private var turnOps: [Op] = []
    /// Exercise the person tapped to edit by voice ("it", "the first set" mean this one).
    var focus: String?
    /// Which bottom tab is showing (0 Workout, 1 History, 2 Progress).
    var selectedTab = 0
    /// Set when a workout is finished, to show the summary.
    var finished: Workout?

    var unit: WeightUnit { didSet { UserDefaults.standard.set(unit.rawValue, forKey: "unit" + keySuffix) } }
    var defaultStyle: ProgressionStyle { didSet { UserDefaults.standard.set(defaultStyle.rawValue, forKey: "progression" + keySuffix) } }
    /// ".preview" for the preview-as-a-new-user store, so changing settings there never touches the real ones.
    let keySuffix: String

    init(context: ModelContext, keySuffix: String = "") {
        self.context = context
        self.keySuffix = keySuffix
        unit = WeightUnit(rawValue: UserDefaults.standard.string(forKey: "unit" + keySuffix) ?? "") ?? .lb
        defaultStyle = ProgressionStyle(rawValue: UserDefaults.standard.string(forKey: "progression" + keySuffix) ?? "") ?? .auto
    }

    // MARK: Reading

    func workouts() -> [Workout] {
        (try? context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.start)]))) ?? []
    }
    func allEntries() -> [SetEntry] { (try? context.fetch(FetchDescriptor<SetEntry>())) ?? [] }
    func infos() -> [ExerciseInfo] { (try? context.fetch(FetchDescriptor<ExerciseInfo>())) ?? [] }
    func info(_ name: String) -> ExerciseInfo? { index().infos[name] }

    /// One read of everything per screen update instead of one per card: sessions by exercise and exercise info by name.
    /// Rebuilt after every save and at most a second later (so iCloud changes show up too).
    struct Index { var rev: Int; var at: Date; var sessions: [String: [Session]]; var infos: [String: ExerciseInfo] }
    @ObservationIgnored private var cachedIndex: Index?
    func index() -> Index {
        if let c = cachedIndex, c.rev == revision, Date.now.timeIntervalSince(c.at) < 1 { return c }
        var by: [String: [Session]] = [:]
        for w in workouts() {
            var per: [String: [SetEntry]] = [:]
            for e in w.sortedEntries { per[e.exercise, default: []].append(e) }
            for (ex, es) in per { by[ex, default: []].append(Session(workout: w, entries: es)) }
        }
        for k in by.keys { by[k]?.sort { $0.date < $1.date } }
        let inf = Dictionary(infos().map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let i = Index(rev: revision, at: .now, sessions: by, infos: inf)
        cachedIndex = i
        return i
    }

    var active: Workout? { workouts().last { $0.end == nil } }
    var finishedWorkouts: [Workout] { workouts().filter { $0.end != nil && !($0.entries ?? []).isEmpty } }

    var knownNames: [String] { Array(Set(allEntries().map(\.exercise))).sorted() }
    var aliases: [String: String] {
        var m: [String: String] = [:]
        for i in infos() { for a in i.aliases { m[a] = i.name } }
        return m
    }

    func resolve(_ raw: String) -> (name: String, known: Bool)? {
        Exercises.resolve(raw, known: knownNames, aliases: aliases)
    }
    func find(_ raw: String) -> String? { Exercises.find(raw, known: knownNames, aliases: aliases) }
    func group(_ name: String) -> MuscleGroup { info(name)?.group ?? Exercises.defaultGroup(for: name) }
    func style(_ name: String) -> ProgressionStyle { info(name)?.progression ?? defaultStyle }

    func title(_ w: Workout) -> String {
        var seen: [MuscleGroup] = []
        for e in w.sortedEntries { let g = group(e.exercise); if g != .other, !seen.contains(g) { seen.append(g) } }
        return seen.isEmpty ? "Workout" : seen.prefix(3).map(\.title).joined(separator: " · ")
    }

    struct Session { let workout: Workout; let entries: [SetEntry]
        var date: Date { entries.first?.date ?? workout.start }
        var isLight: Bool { workout.isLight }
    }

    func sessions(_ ex: String) -> [Session] { index().sessions[ex] ?? [] }

    func lastSession(_ ex: String, skip: Workout? = nil, regularOnly: Bool = false) -> Session? {
        sessions(ex).filter { $0.workout.id != skip?.id && (!regularOnly || !$0.isLight) }.last
    }

    struct Target { var any: Session?; var regular: Session?; var text: String }

    /// For change messages: "warm-up 130 × 10 lb".
    static func short(_ e: SetEntry) -> String { (e.isWarmup ? "warm-up " : "") + setText(e) }

    /// One set, short: "155 lb × 6", "12 reps", "50 min · 10 km".
    static func setText(_ e: SetEntry) -> String {
        if e.isCardio { return Progress.compact([e]) }
        let base = e.weight.map { fmt($0) + " " + e.unit.rawValue + " × " + (e.reps.map { "\($0)" } ?? "?") } ?? (e.reps.map { "\($0) reps" } ?? text(e))
        return base + (e.setNumber == nil && e.sets > 1 ? " (\(e.sets) sets)" : "")
    }

    /// New work sets that beat last time's best: "▲ Bench press 155 × 6 lb: +5 lb vs last time. You beat it 💪".
    struct Win { let exercise: String; let change: String; let now: String }
    func wins(_ ids: [UUID]) -> [Win] {
        var seen: Set<String> = [], out: [Win] = []
        for id in ids {
            guard let e = entry(id), !e.isWarmup, !seen.contains(e.exercise),
                  let p = lastSession(e.exercise, skip: e.workout, regularOnly: true) else { continue }
            let c = Progress.compare([e], p.entries)
            if c.hasPrefix("+") { seen.insert(e.exercise); out.append(Win(exercise: e.exercise, change: c, now: Self.setText(e))) }
        }
        return out
    }

    func target(_ ex: String, skip: Workout?) -> Target {
        let reg = lastSession(ex, skip: skip, regularOnly: true)
        return Target(any: lastSession(ex, skip: skip), regular: reg,
                      text: reg.map { Progress.suggest(ex, $0.entries, style: style(ex)) } ?? "")
    }

    // MARK: Undo

    struct Snapshot { var id: UUID; var exercise: String; var date: Date; var isWarmup: Bool; var sets: Int
        var reps: Int?; var weight: Double?; var unitRaw: String; var setNumber: Int?; var workoutID: UUID?
        var minutes: Double?; var distance: Double?; var distanceUnit: String?
        init(_ e: SetEntry) { id = e.id; exercise = e.exercise; date = e.date; isWarmup = e.isWarmup; sets = e.sets
            reps = e.reps; weight = e.weight; unitRaw = e.unitRaw; setNumber = e.setNumber; workoutID = e.workout?.id
            minutes = e.minutes; distance = e.distance; distanceUnit = e.distanceUnit }
        func apply(_ e: SetEntry) { e.exercise = exercise; e.date = date; e.isWarmup = isWarmup; e.sets = sets
            e.reps = reps; e.weight = weight; e.unitRaw = unitRaw; e.setNumber = setNumber
            e.minutes = minutes; e.distance = distance; e.distanceUnit = distanceUnit }
    }
    enum Op { case added(UUID), edited(Snapshot), deleted(Snapshot), light(UUID, Bool) }

    func beginTurn() { turnOps = [] }
    var turnHasChanges: Bool { !turnOps.isEmpty }
    @discardableResult func endTurn() -> [Op] { if !turnOps.isEmpty { lastOps = turnOps }; return turnOps }

    func undo(_ ops: [Op]) {
        for op in ops.reversed() {
            switch op {
            case .added(let id): if let e = entry(id) { context.delete(e); VoiceLog.shared.setUndone(id) }
            case .edited(let s): if let e = entry(s.id) { s.apply(e) }
            case .deleted(let s):
                let e = SetEntry(exercise: s.exercise); s.apply(e); e.id = s.id
                context.insert(e)
                e.workout = workouts().first { $0.id == s.workoutID } ?? active ?? startWorkout()
            case .light(let wid, let was): workouts().first { $0.id == wid }?.isLight = was
            }
        }
        if ops.count == lastOps.count { lastOps = [] }
        save()
    }
    func undoLast() -> Int { let n = lastOps.count; undo(lastOps); lastOps = []; return n }
    func clearUndo() { lastOps = []; turnOps = [] }

    func entry(_ id: UUID) -> SetEntry? { allEntries().first { $0.id == id } }

    // MARK: Writing

    func save() { try? context.save(); revision += 1 }

    @discardableResult
    func startWorkout() -> Workout {
        if let a = active { return a }
        let w = Workout(); context.insert(w); save(); return w
    }

    /// Finishes the running workout. Empty workouts are discarded.
    @discardableResult
    func finish(auto: Bool = false) -> Workout? {
        guard let w = active else { return nil }
        focus = nil
        if (w.entries ?? []).isEmpty { context.delete(w); save(); return nil }
        w.end = auto ? w.lastActivity.addingTimeInterval(60) : .now
        w.autoFinished = auto
        save()
        if !auto { finished = w }
        return w
    }

    /// The latest workout can be picked up again if its last set was under 3 hours ago (e.g. Finish tapped by accident).
    /// Older ones would be closed again straight away by the 3-hour auto-finish, so they're edited instead.
    func canResume(_ w: Workout) -> Bool {
        guard w.end != nil, w.id == finishedWorkouts.last?.id else { return false }
        return Date.now.timeIntervalSince(w.lastActivity) < 3 * 3600
    }

    /// Re-opens a finished workout. Sets logged since (a new workout started by mistake) move into it.
    @discardableResult
    func resume(_ w: Workout) -> Bool {
        guard canResume(w) else { return false }
        if let a = active, a.id != w.id {
            let moved = a.entries ?? []
            for e in moved { e.workout = w }
            // Save the move first, so deleting the empty workout can never take the moved sets with it.
            try? context.save()
            if (a.entries ?? []).isEmpty { context.delete(a) }
        }
        w.end = nil
        w.autoFinished = false
        finished = nil
        focus = nil
        selectedTab = 0
        save()
        return true
    }

    /// "resume my workout", "I'm not done", "keep going": re-opens the last workout. nil if it wasn't asked for.
    func voiceResume(_ text: String) -> String? {
        let low = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        guard RX.test("^\\s*((wait|oops|oh|no|hold on)[, ]+)?(resume|reopen|re-open|continue|keep going|un-?finish|i'?m not (done|finished)( yet)?|i am not (done|finished)( yet)?|not (done|finished)( yet)?)( (my|the|this|last))?( workout)?( yet)?\\s*[.!]?\\s*$", low) else { return nil }
        if active != nil { return "Your workout is still going. Say your next set." }
        guard let w = finishedWorkouts.last, resume(w) else {
            return "That workout ended over 3 hours ago, so it can't be re-opened. You can still fix its sets in History."
        }
        return "Workout re-opened. Say your next set."
    }

    /// Adds one more set to a workout, copying the last set of that exercise (to adjust in the editor).
    @discardableResult
    func addSet(like e: SetEntry) -> SetEntry {
        let n = SetEntry(exercise: e.exercise, date: e.date.addingTimeInterval(1), isWarmup: e.isWarmup, sets: 1,
                         reps: e.reps, weight: e.weight, unit: e.unit)
        n.minutes = e.minutes; n.distance = e.distance; n.distanceUnit = e.distanceUnit
        context.insert(n)
        n.workout = e.workout
        save()
        return n
    }

    func checkAutoFinish() {
        if let w = active, Date.now.timeIntervalSince(w.lastActivity) > 3 * 3600 { finish(auto: true) }
    }

    /// Saves logged items into the running workout and reports how they compare.
    /// Sane ranges for every saved number. A set outside them is not saved, and the reply asks to say it again.
    enum Limit { static let sets = 20, reps = 200; static let lb = 2000.0, kg = 1000.0, minutes = 600.0, distance = 300.0 }
    nonisolated static func rangeProblem(_ it: LoggedItem) -> String? {
        let u = it.unit ?? .lb
        if let s = it.sets, s > Limit.sets || s < 0 { return "\(s) sets" }
        if let r = it.reps, r > Limit.reps || r < 0 { return "\(r) reps" }
        if let w = it.weight, w > (u == .kg ? Limit.kg : Limit.lb) || w < 0 { return fmt(w) + " " + u.rawValue }
        if let m = it.minutes, m > Limit.minutes || m < 0 { return fmt(m) + " minutes" }
        if let d = it.distance, d > Limit.distance || d < 0 { return fmt(d) + " " + (it.distanceUnit ?? "km") }
        return nil
    }

    func add(_ items: [LoggedItem], raw: String) -> [[String: Any]] {
        checkAutoFinish()
        let w = startWorkout()
        var saved: [SetEntry] = []
        var rejected: [[String: Any]] = []
        for (i, it) in items.enumerated() {
            guard let spoken = it.exercise else { continue }
            if let p = Self.rangeProblem(it) {
                rejected.append(["exercise": spoken, "not_saved": "Not saved: \(p) looks wrong. Ask the user to say it again."]); continue
            }
            let name: String
            if it.exactName { name = Exercises.exact(spoken, known: knownNames) }
            else if let r = resolve(spoken) { name = r.name } else { continue }
            // Minutes only make it cardio when there's no lift in it ("bench 135 x 8, rest 2 minutes" stays a lift).
            let isCardio = (it.minutes != nil || it.distance != nil) && it.weight == nil && it.reps == nil
            if info(name) == nil {
                let g = Exercises.defaultGroup(for: name)
                context.insert(ExerciseInfo(name: name, group: isCardio && g == .other ? .cardio : (it.group ?? g)))
                cachedIndex = nil
            }
            let e = SetEntry(exercise: name, date: Date.now.addingTimeInterval(Double(i) * 0.001), isWarmup: it.isWarmup ?? false,
                             sets: it.setNumber != nil ? 1 : (it.sets ?? 1), reps: it.reps, weight: it.weight,
                             unit: it.weight == nil ? unit : (it.unit ?? unit), setNumber: it.setNumber)
            if isCardio {
                e.isWarmup = false; e.sets = 1; e.reps = nil; e.weight = nil; e.setNumber = nil
                e.minutes = it.minutes; e.distance = it.distance
                e.distanceUnit = it.distance == nil ? nil : (it.distanceUnit == "mi" ? "mi" : "km")
            }
            context.insert(e)
            e.workout = w
            turnOps.append(.added(e.id)); saved.append(e); lastTouched = e.id
        }
        save()
        var seen: [String] = []
        for e in saved where !seen.contains(e.exercise) { seen.append(e.exercise) }
        return rejected + seen.map { ex in
            let t = target(ex, skip: w)
            let today = w.sortedEntries.filter { $0.exercise == ex }
            var r: [String: Any] = ["exercise": ex, "saved_now": Progress.summary(saved.filter { $0.exercise == ex }, words: true),
                                    "saved_short": Progress.summary(saved.filter { $0.exercise == ex }),
                                    "today_so_far": Progress.summary(today, words: true), "light_day": w.isLight]
            if let reg = t.regular {
                r["last_regular_time"] = ["date": day(reg.date), "sets": Progress.summary(reg.entries, words: true)]
                let work = today.filter { !$0.isWarmup }
                let c = work.isEmpty || w.isLight ? "" : Progress.compare(work, reg.entries); r["change_vs_last_regular"] = c.isEmpty ? "same" : c
            }
            return r
        }
    }

    struct EditResult { var before: String; var after: String; var exercise: String }

    @discardableResult
    func edit(_ id: UUID, weight: Double? = nil, unit u: WeightUnit? = nil, reps: Int? = nil, sets: Int? = nil,
              isWarmup: Bool? = nil, exercise: String? = nil, exact: Bool = false,
              minutes: Double? = nil, distance: Double? = nil, distanceUnit: String? = nil) -> EditResult? {
        guard let e = entry(id) else { return nil }
        let before = Snapshot(e), beforeText = Self.short(e)
        turnOps.append(.edited(before))
        if let u { e.unit = u }
        if let weight { e.weight = weight > 0 ? min(weight, e.unit == .kg ? Limit.kg : Limit.lb) : nil }
        if let reps { e.reps = reps > 0 ? min(reps, Limit.reps) : nil }
        if let sets { e.sets = min(Limit.sets, max(1, sets)); e.setNumber = nil }
        if let isWarmup { e.isWarmup = isWarmup }
        if let minutes { e.minutes = minutes > 0 ? min(minutes, Limit.minutes) : nil }
        if let distance { e.distance = distance > 0 ? min(distance, Limit.distance) : nil; if distance > 0 { e.distanceUnit = distanceUnit == "mi" ? "mi" : (distanceUnit == "km" ? "km" : (e.distanceUnit ?? "km")) } }
        if let exercise {
            if exact { e.exercise = Exercises.exact(exercise, known: knownNames) }
            else if let r = resolve(exercise) { e.exercise = r.name }
            if info(e.exercise) == nil { context.insert(ExerciseInfo(name: e.exercise, group: Exercises.defaultGroup(for: e.exercise))); cachedIndex = nil }
        }
        lastTouched = id
        save()
        VoiceLog.shared.setChanged(id, to: "→ " + e.exercise + " " + Self.short(e))
        return EditResult(before: beforeText, after: Self.short(e), exercise: e.exercise)
    }

    @discardableResult
    func delete(_ id: UUID) -> String? {
        guard let e = entry(id) else { return nil }
        let t = e.exercise + " " + Self.text(e)
        turnOps.append(.deleted(Snapshot(e)))
        VoiceLog.shared.setChanged(id, to: "deleted")
        context.delete(e)
        if lastTouched == id { lastTouched = nil }
        save()
        return t
    }

    func setLight(_ on: Bool, workout: Workout? = nil) {
        let w = workout ?? active ?? startWorkout()
        turnOps.append(.light(w.id, w.isLight))
        w.isLight = on
        save()
    }

    /// Deletes every set of one exercise in a workout, as one step that Undo brings back.
    func deleteExercise(_ ex: String, in w: Workout) -> (text: String, ops: [Op]) {
        let es = (w.entries ?? []).filter { $0.exercise == ex }
        let n = es.reduce(0) { $0 + $1.setCount }
        beginTurn()
        for e in es { _ = delete(e.id) }
        if focus == ex { focus = nil }
        let ops = endTurn()
        return ("Deleted \(ex) (\(n) set\(n == 1 ? "" : "s")).", ops)
    }

    /// Deletes one set, as one step that Undo brings back.
    func deleteSet(_ e: SetEntry) -> (text: String, ops: [Op]) {
        beginTurn()
        let t = delete(e.id)
        let ops = endTurn()
        return ("Deleted " + (t ?? "the set") + ".", ops)
    }

    func deleteWorkout(_ w: Workout) { context.delete(w); lastOps = []; save() }

    /// "This is a legs exercise": fixes the muscle group for History titles and the muscle card.
    func setGroup(_ g: MuscleGroup, for ex: String) {
        let i = info(ex) ?? { let n = ExerciseInfo(name: ex, group: g); context.insert(n); return n }()
        i.groupRaw = g.rawValue
        save()
    }

    func setStyle(_ s: ProgressionStyle?, for ex: String?) {
        if let ex {
            let i = info(ex) ?? { let n = ExerciseInfo(name: ex, group: Exercises.defaultGroup(for: ex)); context.insert(n); return n }()
            i.progression = s
        } else if let s { defaultStyle = s }
        save()
    }

    /// "Same as" or rename: moves history and remembers the old name as an alias.
    func merge(_ from: String, into to: String) {
        let typed = to.trimmingCharacters(in: .whitespaces)
        // "bench press" typed on the Flat bench page means the existing "Bench press", not a third exercise.
        let target = knownNames.first { $0.caseInsensitiveCompare(typed) == .orderedSame } ?? find(typed) ?? Exercises.canonical(typed)
        guard !target.isEmpty, target != from else { return }
        for e in allEntries() where e.exercise == from { e.exercise = target }
        let old = info(from)
        let new = info(target) ?? { let n = ExerciseInfo(name: target, group: old?.group ?? Exercises.defaultGroup(for: target)); context.insert(n); return n }()
        new.aliases = Array(Set(new.aliases + (old?.aliases ?? []) + [Exercises.key(from)]))
        if new.progressionRaw == nil { new.progressionRaw = old?.progressionRaw }
        if let old, old !== new { context.delete(old) }
        save()
    }

    static func text(_ e: SetEntry) -> String {
        if e.isCardio { return Progress.cardioText(Progress.cardio([e]), words: false) }
        let parts: [String?] = [e.isWarmup ? "Warm-up" : nil, e.setNumber.map { "Set \($0)" }, e.setNumber == nil && e.sets > 1 ? "\(e.sets) sets" : nil,
                                e.reps.map { "\($0) reps" }, e.weight.map { fmt($0) + " " + e.unit.rawValue } ?? "bodyweight"]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    // MARK: Lookups shared by Claude's tools and the offline reader

    func lastFor(_ name: String, count: Int = 1) -> [String: Any] {
        guard let ex = find(name) else { return ["found": false, "asked": name, "known_exercises": knownNames] }
        let a = active
        let past = sessions(ex).filter { $0.workout.id != a?.id }.reversed().prefix(min(max(count, 1), 5))
        let t = target(ex, skip: a)
        var r: [String: Any] = ["found": true, "exercise": ex, "progression_style": style(ex).rawValue, "next_suggestion": t.text,
                                "sessions": past.map { ["date": day($0.date), "light_day": $0.isLight, "sets": Progress.summary($0.entries, words: true)] as [String: Any] }]
        if past.isEmpty, let today = sessions(ex).last { r["sessions"] = [["date": "today", "sets": Progress.summary(today.entries, words: true)]] }
        if let reg = t.regular, reg.workout.id != past.first?.workout.id {
            r["last_regular"] = ["date": day(reg.date), "sets": Progress.summary(reg.entries, words: true)]
        }
        return r
    }

    func workoutFor(_ which: String, group g: MuscleGroup? = nil) -> [String: Any] {
        let w: Workout?
        if which == "current" || which == "today" { w = active }
        else { w = finishedWorkouts.filter { wk in g == nil || wk.sortedEntries.contains { group($0.exercise) == g } }.last }
        guard let w else { return ["found": false] }
        let es = w.sortedEntries.filter { g == nil || group($0.exercise) == g }
        var names: [String] = []
        for e in es where !names.contains(e.exercise) { names.append(e.exercise) }
        return ["found": true, "date": day(w.start), "title": title(w), "light_day": w.isLight,
                "exercises": names.map { n in ["exercise": n, "sets": Progress.summary(es.filter { $0.exercise == n }, words: true),
                                              "target_next_time": target(n, skip: active).text] }]
    }

    /// What Claude needs to know about the app right now.
    func aiContext() -> String {
        var s = "Now: " + Date.now.formatted(date: .complete, time: .shortened) + ". Default unit: \(unit.rawValue). "
        if let f = focus {
            s += "The person tapped \(f) to edit it by voice. Unless they name another exercise, \"it\", \"that\", \"the first set\", \"the second one\" and so on mean \(f) sets in the current workout: use list_sets, then edit_set or delete_set with exercise \"\(f)\". Sets they describe without an exercise name also go to \(f). "
        }
        if let w = active {
            s += "A workout is running (\(title(w))\(w.isLight ? ", light day" : ""), started \(w.start.formatted(date: .omitted, time: .shortened))). "
            let es = w.sortedEntries
            let order = uniqueNames(es)
            if !order.isEmpty {
                s += "Logged so far today: " + order.map { n in n + " " + Progress.compact(es.filter { $0.exercise == n }) }.joined(separator: "; ") + ". "
                if let lastEx = es.last?.exercise, focus == nil {
                    s += "Their most recent exercise is \(lastEx): a set they describe without naming an exercise (\"another set of 10 at 80\", \"same again\", \"next set 12 reps\") goes to \(lastEx). "
                }
            }
        }
        else { s += "No workout is running; logging starts one. " }
        let names = knownNames
        s += "Exercises they have logged: " + (names.isEmpty ? "none yet" : names.prefix(80).joined(separator: ", ")) + "."
        return s
    }

    // MARK: Tools (names and inputs match the server's tool list)

    func runTool(_ name: String, _ input: [String: Any]) -> Any {
        func int(_ v: Any?) -> Int? { (v as? NSNumber)?.intValue ?? (v as? String).flatMap(Int.init) }
        func dbl(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }
        // With the phone locked (Siri), logging and questions work, but nobody can change or delete your sets.
        if !UIApplication.shared.isProtectedDataAvailable, ["edit_last", "delete_last", "edit_set", "delete_set", "undo_last_turn"].contains(name) {
            return ["ok": false, "reason": "The phone is locked. Unlock it to change or delete sets."]
        }
        switch name {
        case "log_sets":
            let items = (input["items"] as? [[String: Any]] ?? []).map { d in
                LoggedItem(exercise: d["exercise"] as? String, isWarmup: (d["type"] as? String) == "warmup", setNumber: int(d["set_number"]),
                           sets: int(d["sets"]), reps: int(d["reps"]), weight: dbl(d["weight"]),
                           unit: (d["unit"] as? String).flatMap(WeightUnit.init(rawValue:)), group: (d["group"] as? String).flatMap(MuscleGroup.init(rawValue:)),
                           exactName: d["exact_name"] as? Bool ?? false, minutes: dbl(d["minutes"]), distance: dbl(d["distance"]),
                           distanceUnit: d["distance_unit"] as? String)
            }
            return add(items, raw: "")
        case "edit_last":
            guard let id = latestID() else { return ["ok": false, "reason": "nothing logged yet"] as [String: Any] }
            let t = input["type"] as? String
            guard let r = edit(id, weight: dbl(input["weight"]), unit: (input["unit"] as? String).flatMap(WeightUnit.init(rawValue:)),
                               reps: int(input["reps"]), sets: int(input["sets"]), isWarmup: t.map { $0 == "warmup" },
                               exercise: input["exercise"] as? String, minutes: dbl(input["minutes"]), distance: dbl(input["distance"]),
                               distanceUnit: input["distance_unit"] as? String) else { return ["ok": false] }
            return ["before": r.before, "after": r.after, "exercise": r.exercise]
        case "delete_last":
            guard let id = latestID(), let t = delete(id) else { return ["ok": false, "reason": "nothing to delete"] as [String: Any] }
            return ["deleted": t]
        case "search_exercises":
            let q = input["query"] as? String ?? ""
            let wide = Set(Exercises.search(q, limit: 20).map { $0.name })
            return ["matches": Exercises.search(q).map { ["name": $0.name, "group": $0.group] },
                    "your_exercises": knownNames.filter { wide.contains(Exercises.canonical($0)) }] as [String: Any]
        case "list_sets":
            guard let w = pickWorkout(input["which"] as? String) else { return ["found": false] }
            let es = w.sortedEntries
            let exercises: [[String: Any]] = uniqueNames(es).map { ex in
                let sets: [[String: Any]] = es.filter { $0.exercise == ex }.enumerated().map { pair in
                    let e = pair.element
                    if e.isCardio { return ["set_index": pair.offset + 1, "type": "cardio", "minutes": e.minutes ?? 0, "distance": e.distance ?? 0, "distance_unit": e.distanceUnit ?? ""] }
                    return ["set_index": pair.offset + 1, "type": e.isWarmup ? "warmup" : "work", "weight": e.weight ?? 0, "reps": e.reps ?? 0, "count": e.setCount]
                }
                return ["exercise": ex, "sets": sets]
            }
            return ["found": true, "date": day(w.start), "exercises": exercises] as [String: Any]
        case "edit_set":
            let found = findSet(input["exercise"] as? String ?? "", index: int(input["set_index"]) ?? 0, which: input["which"] as? String)
            guard let id = found.id else { return ["ok": false, "reason": found.reason] as [String: Any] }
            let t = input["type"] as? String
            guard let r = edit(id, weight: dbl(input["weight"]), unit: (input["unit"] as? String).flatMap(WeightUnit.init(rawValue:)),
                               reps: int(input["reps"]), sets: int(input["sets"]), isWarmup: t.map { $0 == "warmup" },
                               exercise: input["new_exercise"] as? String, exact: input["exact_name"] as? Bool ?? false,
                               minutes: dbl(input["minutes"]), distance: dbl(input["distance"]), distanceUnit: input["distance_unit"] as? String) else { return ["ok": false] }
            return ["before": r.before, "after": r.after, "exercise": r.exercise]
        case "delete_set":
            let found = findSet(input["exercise"] as? String ?? "", index: int(input["set_index"]) ?? 0, which: input["which"] as? String)
            guard let id = found.id, let t = delete(id) else { return ["ok": false, "reason": found.reason.isEmpty ? "not found" : found.reason] as [String: Any] }
            return ["deleted": t]
        case "undo_last_turn":
            return ["undone_changes": undoLast()]
        case "get_last":
            return lastFor(input["exercise"] as? String ?? "", count: int(input["sessions"]) ?? 1)
        case "get_workout":
            return workoutFor(input["which"] as? String ?? "last", group: (input["group"] as? String).flatMap(MuscleGroup.init(rawValue:)))
        case "get_muscle_coverage":
            return coverageTool(input["period"] as? String)
        case "set_light_day":
            setLight(input["light"] as? Bool ?? true); return ["light": active?.isLight ?? false]
        case "start_or_finish":
            if (input["action"] as? String) == "start" { let w = startWorkout(); return ["started": true, "title": title(w)] as [String: Any] }
            guard let w = finish() else { return ["finished": false, "reason": "no workout running"] as [String: Any] }
            return ["finished": true, "minutes": Int(w.duration / 60)] as [String: Any]
        case "set_progression":
            guard let s = ProgressionStyle(rawValue: input["style"] as? String ?? "") else { return ["ok": false] }
            let ex = (input["exercise"] as? String).map { find($0) ?? resolve($0)?.name ?? $0 }
            setStyle(s, for: ex); return ["ok": true]
        default:
            return ["error": "unknown tool"]
        }
    }

    /// The entry "that" refers to: the last one touched, else the newest in the workout.
    func latestID() -> UUID? {
        if let id = lastTouched, entry(id) != nil { return id }
        return (active ?? finishedWorkouts.last)?.sortedEntries.last?.id
    }

    func pickWorkout(_ which: String?) -> Workout? {
        if which == "last" { return finishedWorkouts.filter { $0.id != active?.id }.last }
        return active ?? finishedWorkouts.last
    }

    /// Finds a set by exercise and its position on screen (1 = first, -1 = last).
    func findSet(_ name: String, index: Int, which: String?) -> (id: UUID?, reason: String) {
        guard let w = pickWorkout(which) else { return (nil, "no workout found") }
        let es = w.sortedEntries
        let names = uniqueNames(es)
        var ex = find(name)
        if let e = ex, !names.contains(e) { ex = nil }
        if ex == nil {
            let k = Exercises.key(name)
            ex = names.first { n in let nk = Exercises.key(n); return !k.isEmpty && (nk.contains(k) || k.contains(nk)) }
        }
        guard let exercise = ex else { return (nil, "no \(name) in that workout; it has " + names.joined(separator: ", ")) }
        let list = es.filter { $0.exercise == exercise }
        let i = index < 0 ? list.count + index : index - 1
        guard i >= 0, i < list.count else { return (nil, "\(exercise) has \(list.count) entries") }
        return (list[i].id, "")
    }

    // MARK: Offline replies (no connection)

    func offlineReply(_ raw: String) -> String {
        var text = raw
        if let f = focus, RX.test("\\d", text),
           !OfflineParser.parse(text, defaultUnit: unit, resolve: { [weak self] in self?.resolve($0)?.name }).contains(where: { $0.exercise != nil }) {
            text = f + " " + text
        }
        let low = text.lowercased()
        if RX.test("^\\s*(undo|that was wrong|delete that|scratch that)", low) {
            if !UIApplication.shared.isProtectedDataAvailable { return "The phone is locked. Unlock it to undo or delete sets." }
            return undoLast() > 0 ? "Undone." : "Nothing to undo."
        }
        // Simple mode can't change sets by voice; never log a correction or a question as a new exercise.
        if RX.test("^\\s*(?:(change|make (it|that|this)|actually|instead|fix|edit|update)\\b|no[, ]|not )", low) {
            return "Simple mode can't change sets by voice. Tap a set to change it."
        }
        if RX.test("\\blight (day|week|workout|session)\\b", low), !RX.test("\\d", low) { setLight(true); return "Marked today as a light day. Your targets won't change." }
        if RX.test("^\\s*(finish|end|done|stop)( (my |the )?workout)?\\s*$", low) { return finish() != nil ? "Workout saved." : "No workout running." }
        if RX.test("^\\s*start( (a |my )?workout)?\\s*$", low) { startWorkout(); return "Workout started. Tell me your first set." }
        // "another one", "one more", "same again": repeat the last set.
        if RX.test("^\\s*(another( one| set)?|one more( set)?|same (again|as before|set)|again|repeat( that)?|do it again)\\s*[.!]?\\s*$", low) {
            guard let e = lastSetNow else { return "Which exercise? Say it with the set, like “bench press, 10 reps at 135”." }
            var it = LoggedItem(exercise: e.exercise, isWarmup: e.isWarmup, sets: 1, reps: e.reps, weight: e.weight, unit: e.unit)
            it.exactName = true; it.minutes = e.minutes; it.distance = e.distance; it.distanceUnit = e.distanceUnit
            _ = add([it], raw: text)
            guard let n = lastTouched.flatMap({ entry($0) }) else { return "Saved." }
            return "✓ \(n.exercise): " + (n.isWarmup ? "warm-up " : "") + Self.setText(n) + "."
        }
        // Only exercises GymTalk knows (its library or yours), so a misheard word never becomes a new exercise.
        let items = OfflineParser.parse(text, defaultUnit: unit) { [weak self] raw in
            guard let r = self?.resolve(raw), r.known else { return nil }
            return r.name
        }.filter { $0.hasData && $0.exercise != nil }
        // A question is answered below, never logged ("should I do 150 for 6 on bench today?").
        let asking = Self.isQuestion(text) || RX.test("^\\s*(should|could|can|what|how|when|why|which)\\b", low)
        if !asking, items.isEmpty, RX.test("\\d", OfflineParser.digits(low)) {
            return "I didn't catch the exercise. Say it like “bench press, 10 reps at 135”."
        }
        if !asking, !items.isEmpty, RX.test("\\d", OfflineParser.digits(low)) {
            // A weight with no reps ("set 2 55") would save as "55 lb × ?": ask for the reps instead.
            if let it = items.first(where: { $0.weight != nil && $0.reps == nil && $0.minutes == nil && $0.distance == nil }), let w = it.weight {
                let ws = w == w.rounded() ? String(Int(w)) : String(w)
                return "\(it.exercise ?? "That"): \(ws) for how many reps? Say it like “\(ws) for 8”."
            }
            // Never save a guess: if any number said wasn't understood, ask again instead.
            guard Self.usesEveryNumber(text, items) else {
                return "I didn't catch all the numbers. Say it like “bench press, 8 reps at 135”."
            }
            return add(items, raw: text).map { r in
                if let bad = r["not_saved"] as? String {
                    return "Didn’t save \(r["exercise"] as? String ?? "that"): " + bad.replacingOccurrences(of: "Not saved: ", with: "").replacingOccurrences(of: " Ask the user to say it again.", with: "") + " Say it again?"
                }
                var s = "✓ \(r["exercise"] as? String ?? ""): \(r["saved_short"] as? String ?? "")."
                if let c = r["change_vs_last_regular"] as? String, c != "same" { s += " \(c) vs last time." }
                return s
            }.joined(separator: " ")
        }
        var t = RX.replace("[^a-z ,]", in: low, with: " ")
        t = RX.replace("\\b(show|me|my|the|last|previous|prior|time|times|workout|workouts|session|what|whats|did|i|do|was|how|much|heavy|bring|pull|up|remind|check|look|on|for|of|a|please|can|you|lift|lifted|go|went|with|sets?|day|tell|about|lately|today|should|aim)\\b", in: t, with: " ")
        var out: [String] = []
        for p in RX.replace("\\band\\b", in: t, with: ",").split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }) {
            if let g = MuscleGroup.allCases.first(where: { $0 != .other && RX.test("^\($0.rawValue.hasSuffix("s") ? String($0.rawValue.dropLast()) : $0.rawValue)s?$", p) }) {
                let w = workoutFor("last", group: g)
                if w["found"] as? Bool == true, let exs = w["exercises"] as? [[String: Any]] {
                    out.append("Last \(g.rawValue) day, \(w["date"] as? String ?? ""): " + exs.map { "\($0["exercise"] as? String ?? "") \($0["sets"] as? String ?? "")" }.joined(separator: "; ") + ".")
                } else { out.append("No \(g.rawValue) workouts yet.") }
                continue
            }
            let l = lastFor(p)
            if l["found"] as? Bool == true, let s = (l["sessions"] as? [[String: Any]])?.first {
                var line = "\(l["exercise"] as? String ?? ""), \(s["date"] as? String ?? "")\((s["light_day"] as? Bool) == true ? " (light day)" : ""): \(s["sets"] as? String ?? "")."
                if let reg = l["last_regular"] as? [String: Any] { line += " Last regular, \(reg["date"] as? String ?? ""): \(reg["sets"] as? String ?? "")." }
                if let n = l["next_suggestion"] as? String, !n.isEmpty { line += " " + n }
                out.append(line)
            } else if let r = resolve(p), r.known { out.append("No \(r.name) logged yet.") }
        }
        if !out.isEmpty { return out.joined(separator: " ") }
        return "I can log sets like “bench 3 sets of 10 at 100” and answer “last time bench” here. For other questions, turn on smart voice in Settings."
    }
}
