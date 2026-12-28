import Foundation

/// Small regex helpers (case-insensitive, ICU syntax like the web version).
enum RX {
    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func re(_ p: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let r = cache[p] { return r }
        let r = try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
        cache[p] = r
        return r
    }
    static func test(_ p: String, _ s: String) -> Bool {
        re(p).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    /// Groups of the first match ("" for groups that did not take part), or nil.
    static func match(_ p: String, _ s: String) -> [String]? {
        guard let m = re(p).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: s) else { return "" }
            return String(s[rr])
        }
    }
    static func all(_ p: String, _ s: String) -> [String] {
        re(p).matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }
    static func replace(_ p: String, in s: String, with t: String) -> String {
        re(p).stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }
}

/// Exercise names: a bundled library of standard exercises (exercises.json, generated
/// by tools/catalog.py and shared with the Claude version) plus the person's own names.
/// Matching is strict: equipment, angle, grip and position make different exercises,
/// and anything not in the library is kept exactly as said.
enum Exercises {
    struct Catalog: Decodable {
        struct Entry: Decodable { let name: String; let group: String; let aliases: [String] }
        let wordmap: [String: String]
        let join: [[String]]
        let stop: [String]
        let exercises: [Entry]
    }
    private final class BundleToken {}

    static let catalog: Catalog = {
        for b in [Bundle.main, Bundle(for: BundleToken.self)] {
            if let url = b.url(forResource: "exercises", withExtension: "json"),
               let d = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(Catalog.self, from: d) { return c }
        }
        return Catalog(wordmap: [:], join: [], stop: [], exercises: [])
    }()
    private static let stopWords = Set(catalog.stop)

    /// Library lookup: comparable key -> standard name, and standard name -> group.
    static let byKey: [String: String] = {
        var m: [String: String] = [:]
        for e in catalog.exercises { for a in [e.name] + e.aliases { let k = ckey(a); if m[k] == nil { m[k] = e.name } } }
        return m
    }()
    static let libraryGroup: [String: MuscleGroup] = {
        var m: [String: MuscleGroup] = [:]
        for e in catalog.exercises { m[e.name] = MuscleGroup(rawValue: e.group) ?? .other }
        return m
    }()

    /// Whole-word starts only ("machine" isn't "chin", "lateral" isn't "lat"). Legs and core are checked
    /// before shoulders so "calf raise" and "leg raise" don't count as shoulders.
    static let keywordGroups: [(String, MuscleGroup)] = [
        ("\\b(bench|chest|fly|flye|flies|pec|push ?ups?|dips?\\b|crossover)", .chest),
        ("\\b(squat|leg|lunge|calf|calves|hip|glute|hamstring|quad|adduct|abduct|step ?up)", .legs),
        ("\\b(abs?\\b|core|plank|crunch|sit ?up|leg raise|hanging|russian twist|ab wheel|hollow)", .core),
        ("\\b(row|pull|chin ?up|chins\\b|lats?\\b|dead|shrug|back)", .back),
        ("\\b(shoulder|overhead|raise|delt|military|lateral|press)", .shoulders),
        ("\\b(curl|tricep|bicep|skull|arms?\\b|pushdown|kickback)", .arms),
    ]
    static let lowerBody = "squat|deadlift|leg press|lunge|hip thrust|calf"

    /// Old-style key, still used for the person's saved "same as" aliases.
    static func key(_ n: String) -> String {
        let words = RX.replace("[^a-z ]", in: n.lowercased(), with: " ").split(separator: " ")
        return words.map { w -> String in
            var s = String(w)
            if s.hasSuffix("es") { s.removeLast(2) } else if s.hasSuffix("s") { s.removeLast() }
            return s
        }.joined(separator: " ")
    }

    private static func single(_ w: String) -> String {
        if w.hasSuffix("sses") || w.hasSuffix("ches") || w.hasSuffix("shes") || w.hasSuffix("xes") { return String(w.dropLast(2)) }
        if w.hasSuffix("ies"), w.count > 4 { return String(w.dropLast(3)) + "y" }
        if w.hasSuffix("ss") || w.count <= 3 { return w }
        return w.hasSuffix("s") ? String(w.dropLast()) : w
    }

    /// Comparable form: "Tris Extention" == "tricep extension"; "DB incline press" == "dumbbell incline press".
    static func ckey(_ x: String) -> String {
        var t = " " + x.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: "") + " "
        t = RX.replace("[^a-z0-9 ]", in: t, with: " ")
        for pair in catalog.join where pair.count == 2 { t = RX.replace(pair[0], in: t, with: pair[1]) }
        let W = catalog.wordmap
        return t.split(separator: " ").map { W[String($0)] ?? String($0) }.filter { !stopWords.contains($0) }
            .map(single).map { W[$0] ?? $0 }.joined(separator: " ")
    }

    /// The library's standard name for something, or the name itself.
    static func canonical(_ name: String) -> String { byKey[ckey(name)] ?? name }

    static func clean(_ raw: String) -> String {
        RX.replace("\\s+", in: raw.lowercased().replacingOccurrences(of: "-", with: " "), with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// What someone said -> exercise name. Order: their "same as" aliases, their own names,
    /// the library (mapped to their own name for the same exercise), else a new exercise.
    static func resolve(_ raw: String, known: [String], aliases: [String: String]) -> (name: String, known: Bool)? {
        let n = clean(raw)
        let k = key(n), ck = ckey(n)
        guard !k.isEmpty, !ck.isEmpty else { return nil }
        if let a = aliases[k] { return (a, true) }
        if let mine = known.first(where: { ckey($0) == ck }) { return (mine, true) }
        if let lib = byKey[ck] {
            if let own = known.first(where: { canonical($0) == lib }) { return (own, true) }
            return (aliases[key(lib)] ?? lib, true)
        }
        return (n.prefix(1).uppercased() + n.dropFirst(), false)
    }

    /// The name exactly as said (tidied), unless it is literally an existing name.
    static func exact(_ raw: String, known: [String]) -> String {
        let k = ckey(raw)
        if let hit = known.first(where: { ckey($0) == k }) { return hit }
        let t = RX.replace("\\s+", in: raw.trimmingCharacters(in: .whitespaces), with: " ").lowercased()
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// Find an already-logged exercise from loose words ("bench", "lats"), for questions.
    static func find(_ part: String, known: [String], aliases: [String: String]) -> String? {
        guard let r = resolve(part, known: known, aliases: aliases) else { return nil }
        if known.contains(r.name) { return r.name }
        let k = key(part)
        guard !k.isEmpty else { return nil }
        return known.first { let nk = key($0); return nk.contains(k) || k.contains(nk) }
    }

    static let cardioLibrary: Set<String> = ["Rowing machine", "Treadmill", "Stationary bike", "Assault bike", "Cycling", "Elliptical",
                                             "Arc trainer", "Stair climber", "Incline walk", "Walking", "Outdoor run", "Ski erg",
                                             "Swimming", "Jump rope"]
    static let cardioWords = "\\b(bike|biking|cycl\\w*|spin|treadmill|run|running|jog\\w*|walk\\w*|rower|rowing machine|elliptical|stair\\w*|stepper|ski ?erg|cardio|swim\\w*|jump rope)\\b"

    static func defaultGroup(for name: String) -> MuscleGroup {
        let lowName = name.lowercased()
        // The library knows best ("Walking lunges" is legs, not a walk), then cardio words, then keywords.
        if let g = libraryGroup[canonical(name)] { return g }
        if cardioLibrary.contains(canonical(name)) || (RX.test(cardioWords, lowName) && !RX.test("cable|seated|barbell|dumbbell|lunge|weighted|farmer", lowName)) { return .cardio }
        let low = name.lowercased()
        return keywordGroups.first { RX.test($0.0, low) }?.1 ?? .other
    }

    /// Library search by shared words, best first.
    static func search(_ q: String, limit: Int = 8) -> [(name: String, group: String)] {
        let qw = Set(ckey(q).split(separator: " ").map(String.init))
        guard !qw.isEmpty else { return [] }
        var scored: [(String, String, Double)] = []
        for e in catalog.exercises {
            var best = 0.0
            for a in [e.name] + e.aliases {
                let w = ckey(a).split(separator: " ").map(String.init)
                let hit = w.filter { qw.contains($0) }.count
                best = max(best, Double(hit) / Double(max(w.count, qw.count)))
            }
            if best > 0 { scored.append((e.name, e.group, best)) }
        }
        return scored.sorted { $0.2 > $1.2 }.prefix(limit).map { ($0.0, $0.1) }
    }
}
