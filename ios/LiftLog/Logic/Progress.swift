import Foundation

/// Anything that looks like a logged set (SetEntry, or plain values in tests).
protocol SetLike {
    var isWarmup: Bool { get }
    var setCount: Int { get }
    var reps: Int? { get }
    var weight: Double? { get }
    var unit: WeightUnit { get }
    var minutes: Double? { get }
    var distance: Double? { get }
    var distanceUnit: String? { get }
}
extension SetLike {
    var minutes: Double? { nil }
    var distance: Double? { nil }
    var distanceUnit: String? { nil }
}
extension SetEntry: SetLike {}

struct OneSet: Equatable { var weight: Double?; var reps: Int?; var warm: Bool; var unit: WeightUnit = .lb }

/// kg ↔ lb, rounded to the nearest 0.5, so 70 kg and 155 lb compare fairly.
func convert(_ w: Double, from: WeightUnit, to: WeightUnit) -> Double {
    guard from != to, w != 0 else { return w }
    return ((to == .lb ? w * 2.20462 : w / 2.20462) * 2).rounded() / 2
}

func fmt(_ d: Double) -> String {
    d.rounded() == d ? String(Int(d)) : String(format: "%.1f", d)
}

enum Progress {
    static let topReps = 12, lowReps = 8

    // MARK: Cardio (minutes and/or distance)

    struct Cardio { var min: Double; var dist: Double; var unit: String }
    static func isCardio(_ es: [SetLike]) -> Bool { es.contains { $0.minutes != nil || $0.distance != nil } }
    /// Totals in one unit: miles and km are converted to the first unit used, never added as-is.
    static func cardio(_ es: [SetLike], in target: String? = nil) -> Cardio {
        let c = es.filter { $0.minutes != nil || $0.distance != nil }
        let u = target ?? c.compactMap { $0.distanceUnit }.first ?? "km"
        let dist = c.reduce(0.0) { sum, e in
            guard let d = e.distance else { return sum }
            let from = e.distanceUnit ?? "km"
            return sum + (from == u ? d : (u == "mi" ? d / 1.60934 : d * 1.60934))
        }
        return Cardio(min: c.reduce(0) { $0 + ($1.minutes ?? 0) }, dist: (dist * 10).rounded() / 10, unit: u)
    }
    static func pace(_ t: Cardio) -> String {
        guard t.min > 0, t.dist > 0 else { return "" }
        return String(format: "%.1f", t.dist / (t.min / 60)).replacingOccurrences(of: ".0", with: "") + " \(t.unit)/h"
    }
    /// "50 min · 10 km" (short) or "50 minutes, 10 km (12 km/h)" (words).
    static func cardioText(_ t: Cardio, words: Bool, withPace: Bool = true) -> String {
        var a: [String] = []
        if t.min > 0 { a.append(fmt(t.min) + (words ? (t.min == 1 ? " minute" : " minutes") : " min")) }
        if t.dist > 0 { a.append(fmt(t.dist) + " " + t.unit) }
        let p = withPace ? pace(t) : ""
        return a.joined(separator: words ? ", " : " · ") + (p.isEmpty ? "" : (words ? " (\(p))" : " · \(p)"))
    }

    static func expand(_ es: [SetLike]) -> [OneSet] {
        es.flatMap { e in Array(repeating: OneSet(weight: e.weight, reps: e.reps, warm: e.isWarmup, unit: e.unit), count: e.setCount) }
    }
    static func unit(_ es: [SetLike]) -> WeightUnit { es.first(where: { $0.weight != nil })?.unit ?? es.first?.unit ?? .lb }
    static func work(_ es: [SetLike]) -> [SetLike] { let w = es.filter { !$0.isWarmup }; return w.isEmpty ? es : w }

    private static func list(_ a: [String]) -> String {
        a.count < 2 ? a.joined() : a.dropLast().joined(separator: ", ") + " and " + a.last!
    }

    private static func part(_ es: [SetLike], label: String, words: Bool) -> String {
        let u = unit(es).rawValue
        let s = expand(es), n = s.count
        let L = (label.isEmpty ? "" : label + " ") + "set" + (n > 1 ? "s" : "")
        let same = s.allSatisfy { $0 == OneSet(weight: s[0].weight, reps: s[0].reps, warm: $0.warm, unit: s[0].unit) }
        if words {
            if same {
                return "\(n) \(L)" + (s[0].reps.map { " of \($0)" } ?? "") + (s[0].weight.map { " at \(fmt($0)) \(u)" } ?? " at bodyweight")
            }
            return "\(n) \(L) at " + list(s.map { ($0.weight.map(fmt) ?? "bodyweight") + ($0.reps.map { " (×\($0))" } ?? "") }) + (s.contains { $0.weight != nil } ? " \(u)" : "")
        }
        // One format everywhere: "155 lb × 6", with the number of sets after it.
        func one(_ x: OneSet) -> String { (x.weight.map { fmt($0) + " \(u)" } ?? "BW") + (x.reps.map { " × \($0)" } ?? "") }
        let label = label.isEmpty ? "" : label + " "
        if same { return one(s[0]) + (n > 1 ? " (\(n) \(label)sets)" : (label.isEmpty ? "" : " (\(label.trimmingCharacters(in: .whitespaces)))")) }
        return s.map(one).joined(separator: ", ")
    }

    /// "2 warm-up sets at 45 lb, then 3 work sets of 12 at 125 lb" (words) or "3 × 12 @ 125 lb + 2 warm-ups".
    /// What to beat from last time: "150 × 6 lb", or for cardio "10 km in 50 min".
    static func beatText(_ es: [SetLike]) -> String {
        if isCardio(es) {
            let t = cardio(es)
            return [t.dist > 0 ? fmt(t.dist) + " " + t.unit : nil, t.min > 0 ? (t.dist > 0 ? "in " : "") + fmt(t.min) + " min" : nil]
                .compactMap { $0 }.joined(separator: " ")
        }
        let t = top(es)
        if t.weight > 0 { return fmt(t.weight) + " " + t.unit.rawValue + " × " + (t.maxReps.map { "\($0)" } ?? "?") }
        return t.maxReps.map { "\($0) reps" } ?? ""
    }

    static func summary(_ es: [SetLike], words: Bool = false) -> String {
        if isCardio(es) { return cardioText(cardio(es), words: words) }
        let W = es.filter { $0.isWarmup }, K = es.filter { !$0.isWarmup }
        if !words, !W.isEmpty, !K.isEmpty {
            let n = expand(W).count
            return part(K, label: "", words: false) + " + \(n) warm-up" + (n > 1 ? "s" : "")
        }
        var o: [String] = []
        if !W.isEmpty { o.append(part(W, label: "warm-up", words: words)) }
        if !K.isEmpty { o.append(part(K, label: !W.isEmpty && words ? "work" : "", words: words)) }
        return o.joined(separator: words ? ", then " : " + ")
    }

    struct Top { var weight: Double; var count: Int; var minReps: Int?; var maxReps: Int?; var unit: WeightUnit }

    /// Heaviest work set (in `target` units if given, else the session's own unit).
    static func top(_ es: [SetLike], in target: WeightUnit? = nil) -> Top {
        let w = work(es), u = target ?? unit(w)
        let s = expand(w).map { x -> OneSet in var y = x; y.weight = x.weight.map { convert($0, from: x.unit, to: u) }; return y }
        let W = s.map { $0.weight ?? 0 }.max() ?? 0
        let rs = s.filter { ($0.weight ?? 0) == W }.compactMap { $0.reps }
        return Top(weight: W, count: s.count, minReps: rs.min(), maxReps: rs.max(), unit: u)
    }

    /// One line: "3 sets · 130×12 lb".
    static func compact(_ es: [SetLike]) -> String {
        if isCardio(es) { return cardioText(cardio(es), words: false, withPace: false) }
        let t = top(es)
        let best = t.weight > 0 ? fmt(t.weight) + " \(t.unit.rawValue)" + (t.maxReps.map { " × \($0)" } ?? "") : (t.maxReps.map { "\($0) reps" } ?? "BW")
        return "\(t.count) set\(t.count > 1 ? "s" : "") · \(best)"
    }

    static func increment(_ exercise: String, _ u: WeightUnit) -> Double {
        RX.test(Exercises.lowerBody, exercise) ? u.increment * 2 : u.increment
    }

    static func suggest(_ exercise: String, _ es: [SetLike], style: ProgressionStyle) -> String {
        if isCardio(es) {
            let t = cardio(es), inc = t.unit == "mi" ? 0.25 : 0.5
            if t.min > 0, t.dist > 0 { return "Try \(fmt(t.dist + inc)) \(t.unit) in \(fmt(t.min)) min, or \(fmt(t.dist)) \(t.unit) a little faster." }
            if t.dist > 0 { return "Try \(fmt(t.dist + inc)) \(t.unit)." }
            return "Try \(fmt(t.min + 5)) min, or the same time a little harder."
        }
        let t = top(es), u = t.unit.rawValue, inc = increment(exercise, t.unit)
        let sets = "\(t.count) set\(t.count > 1 ? "s" : "")"
        guard t.weight > 0 else {
            return t.minReps.map { "Aim for \($0 + 1) reps on each set." } ?? "Add 1 rep per set, or one more set."
        }
        let W = fmt(t.weight), up = fmt(t.weight + inc)
        switch style {
        case .weight:
            return "Try \(up) \(u)" + (t.minReps.map { " for \(sets) of \($0)." } ?? " for \(sets).")
        case .reps:
            return t.minReps.map { "Stay at \(W) \(u), aim for \($0 + 1) reps." } ?? "Stay at \(W) \(u), add a rep per set."
        case .auto:
            guard let low = t.minReps, let best = t.maxReps else { return "Try \(up) \(u), or stay at \(W) and add a rep." }
            // Rep range follows how you train this lift (your best set): heavy (≤6), middle (7–9) or higher reps (10+).
            let (lo, hi) = best <= 6 ? (4, 6) : best <= 10 ? (6, 10) : (lowReps, topReps)
            if low >= hi { return "You hit \(low) reps, so try \(up) \(u) for \(lo)+." }
            // The best set reached the top but others didn't: bring every set up before adding weight.
            if best >= hi { return "Stay at \(W) \(u) and get every set to \(hi) reps (your lowest was \(low)). Then add weight." }
            return "Stay at \(W) \(u), aim for \(low + 1) reps. Add weight at \(hi)."
        }
    }

    /// "+5 lb", "+2 reps", "" when nothing went up or down.
    static func compare(_ now: [SetLike], _ prev: [SetLike]) -> String {
        if isCardio(now) || isCardio(prev) {
            let a = cardio(now), b = cardio(prev, in: cardio(now).unit)
            if a.dist > 0, b.dist > 0, a.min > 0, b.min > 0, a.dist == b.dist {
                let d = b.min - a.min
                return d == 0 ? "" : (d > 0 ? "+" : "−") + fmt(abs(d)) + " min " + (d > 0 ? "faster" : "slower")   // the sign marks a win for callers
            }
            if a.dist > 0, b.dist > 0 { let d = a.dist - b.dist; return d == 0 ? "" : (d > 0 ? "+" : "−") + fmt(abs(d)) + " " + a.unit }
            if a.min > 0, b.min > 0 { let d = a.min - b.min; return d == 0 ? "" : (d > 0 ? "+" : "−") + fmt(abs(d)) + " min" }
            return ""
        }
        let a = top(now), b = top(prev, in: top(now).unit)
        var o: [String] = []
        if a.weight > 0, b.weight > 0, a.weight != b.weight {
            let d = a.weight - b.weight
            o.append((d > 0 ? "+" : "−") + fmt(abs(d)) + " " + a.unit.rawValue)
        }
        // Same top weight: compare the best set's reps (what the live reply and "new best" use too).
        if a.weight == b.weight, let x = a.maxReps, let y = b.maxReps, x != y {
            let d = x - y
            o.append((d > 0 ? "+" : "−") + "\(abs(d)) rep" + (abs(d) > 1 ? "s" : ""))
        }
        return o.joined(separator: ", ")
    }
}
