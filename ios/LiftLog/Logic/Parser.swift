import Foundation

/// One group of sets as understood from speech (by Claude or the offline reader).
struct LoggedItem: Equatable {
    var exercise: String?
    var isWarmup: Bool?
    var setNumber: Int?
    var sets: Int?
    var reps: Int?
    var weight: Double?
    var unit: WeightUnit?
    var group: MuscleGroup?
    var exactName = false
    var minutes: Double? = nil
    var distance: Double? = nil
    var distanceUnit: String? = nil

    var hasData: Bool { sets != nil || reps != nil || weight != nil || setNumber != nil || minutes != nil || distance != nil }
}

/// Offline reader for simple phrases, used when Claude can't be reached.
enum OfflineParser {
    static let numberWords: [String: Int] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
                                             "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50]
    static let ordinals: [String: Int] = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6]
    static let filler = "\\b(i|i've|ive|just|did|do|done|doing|my|a|an|the|of|at|with|for|on|um|uh|okay|ok|so|now|today|sets?|reps?|pounds?|lbs?|kgs?|x|each|number|bodyweight|body weight|went|made|got|then|after|that|those|in|minutes?|mins?|km|miles?)\\b"

    static func chunk(_ raw: String, defaultUnit: WeightUnit, resolve: (String) -> String?) -> LoggedItem? {
        var t = " " + raw.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "#", with: " ") + " "
        t = RX.replace("[!?]", in: t, with: " ")
        for (w, n) in numberWords { t = RX.replace("\\b\(w)\\b", in: t, with: String(n)) }
        var it = LoggedItem()
        func cut(_ s: String) { if let r = t.range(of: s) { t.replaceSubrange(r, with: " ") } }
        // Cardio: hours / minutes / seconds and km / miles.
        var mins: Double? = nil
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:hours?|hrs?)\\b", t) { mins = (Double(m[1]) ?? 0) * 60; cut(m[0]) }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:minutes?|mins?)\\b", t) { mins = (mins ?? 0) + (Double(m[1]) ?? 0); cut(m[0]) }
        if let m = RX.match("(\\d+)\\s*(?:seconds?|secs?)\\b", t) { mins = (mins ?? 0) + ((Double(m[1]) ?? 0) / 6).rounded() / 10; cut(m[0]) }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:km|kms|kilometers?|kilometres?|k)\\b", t) { it.distance = Double(m[1]); it.distanceUnit = "km"; cut(m[0]) }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:miles?|mi)\\b", t) { it.distance = Double(m[1]); it.distanceUnit = "mi"; cut(m[0]) }
        if let mins { it.minutes = (mins * 10).rounded() / 10 }
        if it.minutes != nil || it.distance != nil {
            var name = RX.replace(filler, in: t, with: " ")
            name = RX.replace("[^a-z ]", in: name, with: " ")
            name = RX.replace("\\s+", in: name, with: " ").trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { it.exercise = resolve(name) }
            return it
        }
        // "135 x 8 x 3" = weight × reps × sets.
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:x|by)\\s*(\\d+)\\s*(?:x|by)\\s*(\\d+)\\b", t) {
            it.weight = Double(m[1]); it.reps = Int(m[2]); it.sets = Int(m[3]); cut(m[0])
        }
        if let m = RX.match("\\bwarm\\s*ups?\\b|\\bwarming up\\b", t) { it.isWarmup = true; cut(m[0]) }
        if let m = RX.match("\\bwork(ing)?\\b(?=\\s*(\\d+\\s*)?sets?)", t) { it.isWarmup = false; cut(m[0]) }
        if let m = RX.match("\\b(first|second|third|fourth|fifth|sixth)\\s*set\\b", t) { it.setNumber = ordinals[m[1]]; cut(m[0]) }
        if let m = RX.match("\\bset\\s*(?:number\\s*)?(\\d+)\\b", t) { it.setNumber = Int(m[1]); cut(m[0]) }
        if let m = RX.match("(\\d+)\\s*sets?\\s*of\\s*(\\d+)(\\s*reps?)?", t) { it.sets = Int(m[1]); it.reps = Int(m[2]); cut(m[0]) }
        if it.sets == nil, let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:x|by)\\s*(\\d+)\\b", t) {
            // "135 x 8" and "15 x 12" are weight × reps; "3 x 10" and "5 x 5" are sets × reps.
            if let a = Double(m[1]), a > 10, it.weight == nil { it.weight = a } else { it.sets = Int(Double(m[1]) ?? 0) }
            it.reps = it.reps ?? Int(m[2]); cut(m[0])
        }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(lbs?|pounds?|kgs?|kilos?|kilograms?)\\b", t) {
            it.weight = Double(m[1]); it.unit = m[2].hasPrefix("k") ? .kg : .lb; cut(m[0])
        }
        if it.sets == nil, let m = RX.match("(\\d+)\\s*sets?\\b", t) { it.sets = Int(m[1]); cut(m[0]) }
        if it.reps == nil, let m = RX.match("(\\d+)\\s*(reps?|repetitions?|times)\\b", t) { it.reps = Int(m[1]); cut(m[0]) }
        if it.weight == nil, it.reps == nil, let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*for\\s*(\\d+)\\b", t) { it.weight = Double(m[1]); it.reps = Int(m[2]); cut(m[0]) }
        if it.weight == nil, let m = RX.match("\\b(?:at|with)\\s*(\\d+(?:\\.\\d+)?)", t) { it.weight = Double(m[1]); cut(m[0]) }
        // "315 pounds for 5", "140 kg for 5": the number after "for" is reps.
        if it.reps == nil, let m = RX.match("\\bfor\\s*(\\d+)\\b", t) { it.reps = Int(m[1]); cut(m[0]) }
        for n in RX.all("\\d+(?:\\.\\d+)?", t) {
            let v = Double(n) ?? 0
            if it.weight == nil, v >= 20 { it.weight = v }
            else if it.sets == nil, it.setNumber == nil, v <= 10 { it.sets = Int(v) }
            else if it.reps == nil { it.reps = Int(v) }
            cut(n)
        }
        if it.weight != nil, it.unit == nil { it.unit = defaultUnit }
        var name = RX.replace(filler, in: t, with: " ")
        name = RX.replace("[^a-z ]", in: name, with: " ")
        name = RX.replace("\\s+", in: name, with: " ").trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { it.exercise = resolve(name) }
        return (it.exercise == nil && !it.hasData && it.isWarmup == nil) ? nil : it
    }

    /// Splits a sentence into chunks and stitches them into logged items,
    /// e.g. "bench set 1 45, set 2 55" -> two items for Bench press.
    static func parse(_ text: String, defaultUnit: WeightUnit, resolve: (String) -> String?) -> [LoggedItem] {
        let pattern = "\\.(?=\\s|$)|[,;\\n]|\\band then\\b|\\bthen\\b|\\balso\\b|\\band\\b|\\bnext\\b"
        // Rest between sets isn't an exercise: "rest 2 minutes", "rested 90 seconds", "took a break".
        let cleaned = RX.replace("(?i)\\b(rest(ed|ing)?|break|breather)\\b[^,.;\\n]*", in: text, with: " ")
        let chunks = RX.replace(pattern, in: cleaned, with: "|").split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var out: [LoggedItem] = []
        var pending: LoggedItem?
        for c in chunks {
            guard let p = chunk(c, defaultUnit: defaultUnit, resolve: resolve) else { continue }
            if p.exercise != nil {
                if var cur = out.last, cur.exercise == p.exercise, !cur.hasData {
                    merge(&cur, p); out[out.count - 1] = cur
                } else {
                    var n = pending ?? LoggedItem(); merge(&n, p); n.exercise = p.exercise
                    pending = nil; out.append(n)
                }
            } else if var cur = out.last {
                let clash = (p.setNumber != nil && cur.setNumber != nil) || (p.sets != nil && cur.sets != nil) ||
                    (p.reps != nil && cur.reps != nil) || (p.weight != nil && cur.weight != nil) ||
                    (p.minutes != nil && cur.minutes != nil) || (p.distance != nil && cur.distance != nil) ||
                    (p.isWarmup != nil && cur.isWarmup != nil && p.isWarmup != cur.isWarmup)
                if clash { var n = p; n.exercise = cur.exercise; out.append(n) }
                else { merge(&cur, p); out[out.count - 1] = cur }
            } else {
                var n = pending ?? LoggedItem(); merge(&n, p); pending = n
            }
        }
        if out.contains(where: { $0.isWarmup == true }) {
            for i in out.indices where out[i].isWarmup == nil { out[i].isWarmup = false }
        }
        return out
    }

    private static func merge(_ a: inout LoggedItem, _ b: LoggedItem) {
        a.exercise = b.exercise ?? a.exercise
        a.isWarmup = b.isWarmup ?? a.isWarmup
        a.setNumber = b.setNumber ?? a.setNumber
        a.sets = b.sets ?? a.sets
        a.reps = b.reps ?? a.reps
        a.weight = b.weight ?? a.weight
        a.unit = b.unit ?? a.unit
        a.minutes = b.minutes ?? a.minutes
        a.distance = b.distance ?? a.distance
        a.distanceUnit = b.distanceUnit ?? a.distanceUnit
    }
}
