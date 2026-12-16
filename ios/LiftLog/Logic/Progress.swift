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

struct OneSet: Equatable { var weight: Double?; var reps: Int?; var warm: Bool }

func fmt(_ d: Double) -> String {
    d.rounded() == d ? String(Int(d)) : String(format: "%.1f", d)
}

enum Progress {
    static let topReps = 12, lowReps = 8

    // MARK: Cardio (minutes and/or distance)

    struct Cardio { var min: Double; var dist: Double; var unit: String }
    static func isCardio(_ es: [SetLike]) -> Bool { es.contains { $0.minutes != nil || $0.distance != nil } }
    static func cardio(_ es: [SetLike]) -> Cardio {
        let c = es.filter { $0.minutes != nil || $0.distance != nil }
        return Cardio(min: c.reduce(0) { $0 + ($1.minutes ?? 0) }, dist: c.reduce(0) { $0 + ($1.distance ?? 0) },
                      unit: c.compactMap { $0.distanceUnit }.first ?? "km")
    }
    static func pace(_ t: Cardio) -> String {
        guard t.min > 0, t.dist > 0 else { return "" }
        return String(format: "%.1f", t.dist / (t.min / 60)).replacingOccurrences(of: ".0", with: "") + " \(t.unit)/h"
    }
    /// "50 min · 10 km" (short) or "50 minutes, 10 km (12 km/h)" (words).
    static func cardioText(_ t: Cardio, words: Bool, withPace: Bool = true) -> String {
        var a: [String] = []
        if t.min > 0 { a.append(fmt(t.min) + (words ? " minutes" : " min")) }
        if t.dist > 0 { a.append(fmt(t.dist) + " " + t.unit) }
        let p = withPace ? pace(t) : ""
        return a.joined(separator: words ? ", " : " · ") + (p.isEmpty ? "" : (words ? " (\(p))" : " · \(p)"))
    }

    static func expand(_ es: [SetLike]) -> [OneSet] {
        es.flatMap { e in Array(repeating: OneSet(weight: e.weight, reps: e.reps, warm: e.isWarmup), count: e.setCount) }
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
        let same = s.allSatisfy { $0 == OneSet(weight: s[0].weight, reps: s[0].reps, warm: $0.warm) }
        if words {
            if same {
                return "\(n) \(L)" + (s[0].reps.map { " of \($0)" } ?? "") + (s[0].weight.map { " at \(fmt($0)) \(u)" } ?? " at bodyweight")
            }
            return "\(n) \(L) at " + list(s.map { ($0.weight.map(fmt) ?? "bodyweight") + ($0.reps.map { " (×\($0))" } ?? "") }) + (s.contains { $0.weight != nil } ? " \(u)" : "")
        }
        if same {
            if let r = s[0].reps { return "\(n) × \(r)" + (s[0].weight.map { " @ \(fmt($0)) \(u)" } ?? " · BW") }
            return "\(n) set\(n > 1 ? "s" : "")" + (s[0].weight.map { " @ \(fmt($0)) \(u)" } ?? " · BW")
        }
        return s.map { ($0.weight.map(fmt) ?? "BW") + ($0.reps.map { "×\($0)" } ?? "") }.joined(separator: ", ") + (s.contains { $0.weight != nil } ? " \(u)" : "")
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
        if t.weight > 0 { return fmt(t.weight) + " × " + (t.maxReps.map { "\($0)" } ?? "?") + " " + t.unit.rawValue }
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

    static func top(_ es: [SetLike]) -> Top {
        let w = work(es), s = expand(w)
        let W = s.map { $0.weight ?? 0 }.max() ?? 0
        let rs = s.filter { ($0.weight ?? 0) == W }.compactMap { $0.reps }
        return Top(weight: W, count: s.count, minReps: rs.min(), maxReps: rs.max(), unit: unit(w))
    }

    /// One line: "3 sets · 130×12 lb".
    static func compact(_ es: [SetLike]) -> String {
        if isCardio(es) { return cardioText(cardio(es), words: false, withPace: false) }
        let t = top(es)
        let best = t.weight > 0 ? fmt(t.weight) + (t.maxReps.map { "×\($0)" } ?? "") + " \(t.unit.rawValue)" : (t.maxReps.map { "\($0) reps" } ?? "BW")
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
            guard let r = t.minReps else { return "Try \(up) \(u), or stay at \(W) and add a rep." }
            if r >= topReps { return "You hit \(r) reps, so try \(up) \(u) for \(lowReps)+." }
            return "Stay at \(W) \(u), aim for \(r + 1) reps. Add weight at \(topReps)."
        }
    }

    /// "+5 lb", "+2 reps", "" when nothing went up or down.
    static func compare(_ now: [SetLike], _ prev: [SetLike]) -> String {
        if isCardio(now) || isCardio(prev) {
            let a = cardio(now), b = cardio(prev)
            if a.dist > 0, b.dist > 0, a.min > 0, b.min > 0, a.dist == b.dist {
                let d = b.min - a.min
                return d == 0 ? "" : (d > 0 ? "+" : "−") + fmt(abs(d)) + " min " + (d > 0 ? "faster" : "slower")
            }
            if a.dist > 0, b.dist > 0 { let d = a.dist - b.dist; return d == 0 ? "" : (d > 0 ? "+" : "−") + fmt(abs(d)) + " " + a.unit }
            if a.min > 0, b.min > 0 { let d = a.min - b.min; return d == 0 ? "" : (d > 0 ? "+" : "−") + fmt(abs(d)) + " min" }
            return ""
        }
        let a = top(now), b = top(prev)
        var o: [String] = []
        if a.weight > 0, b.weight > 0, a.weight != b.weight {
            let d = a.weight - b.weight
            o.append((d > 0 ? "+" : "−") + fmt(abs(d)) + " " + a.unit.rawValue)
        }
        if a.weight == b.weight, let x = a.minReps, let y = b.minReps, x != y {
            let d = x - y
            o.append((d > 0 ? "+" : "−") + "\(abs(d)) rep" + (abs(d) > 1 ? "s" : ""))
        }
        return o.joined(separator: ", ")
    }
}
