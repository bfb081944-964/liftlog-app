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
    /// Sets came from a leftover small number nobody labelled ("bench 35 2 for 5"), so it's a guess.
    var guessedSets = false

    var hasData: Bool { sets != nil || reps != nil || weight != nil || setNumber != nil || minutes != nil || distance != nil }
}

/// Offline reader for simple phrases, used when Claude can't be reached.
enum OfflineParser {
    static let numberWords: [String: Int] = ["zero": 0, "oh": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                                             "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
                                             "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
                                             "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]

    /// Spoken numbers to digits, the way people say weights: "twenty five" → 25, "one thirty five" → 135,
    /// "two twenty five" → 225, "one fifteen" → 115, "one oh five" → 105, "one hundred and five" → 105.
    /// Separate numbers stay separate: "three sets of ten" → "3 sets of 10". ("oh" counts only inside a number.)
    static func digits(_ raw: String) -> String {
        let tokens = raw.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        var i = 0
        func val(_ k: Int) -> Int? {
            guard k < tokens.count else { return nil }
            let w = tokens[k].lowercased().trimmingCharacters(in: .punctuationCharacters)
            return w == "oh" ? nil : numberWords[w]
        }
        func isOh(_ k: Int) -> Bool { k < tokens.count && tokens[k].lowercased().trimmingCharacters(in: .punctuationCharacters) == "oh" }
        func isWord(_ k: Int, _ w: String) -> Bool { k < tokens.count && tokens[k].lowercased().trimmingCharacters(in: .punctuationCharacters) == w }
        /// Reads a tens group at k: "thirty five" → (35, 2), "fifteen" → (15, 1), "five" → (5, 1).
        func twoDigit(_ k: Int) -> (Int, Int)? {
            guard let a = val(k) else { return nil }
            if a >= 20, a % 10 == 0, let b = val(k + 1), (1...9).contains(b) { return (a + b, 2) }
            return (a, 1)
        }
        let sideWords: Set<String> = ["arm", "arms", "armed", "leg", "legs", "legged", "hand", "handed", "side", "sided"]
        while i < tokens.count {
            // "one arm row", "one leg press": part of the exercise name, not a number.
            if isWord(i, "one"), i + 1 < tokens.count, sideWords.contains(tokens[i + 1].lowercased().trimmingCharacters(in: .punctuationCharacters)) {
                out.append(tokens[i]); i += 1; continue
            }
            guard let a = val(i) else { out.append(tokens[i]); i += 1; continue }
            // "one hundred (and) five"
            if (1...9).contains(a), isWord(i + 1, "hundred") {
                var n = a * 100, used = 2
                if isWord(i + 2, "and"), let p = twoDigit(i + 3) { n += p.0; used = 3 + p.1 }
                else if let p = twoDigit(i + 2) { n += p.0; used = 2 + p.1 }
                out.append(String(n)); i += used; continue
            }
            // "one oh five" → 105
            if (1...9).contains(a), isOh(i + 1), let b = val(i + 2), (1...9).contains(b) { out.append(String(a * 100 + b)); i += 3; continue }
            // "one thirty five", "two twenty five", "three fifteen" → hundreds when a single digit is followed by a tens group
            if (1...4).contains(a), let b = val(i + 1), b >= 20, b % 10 == 0, let p = twoDigit(i + 1) {
                out.append(String(a * 100 + p.0)); i += 1 + p.1; continue
            }
            if (1...2).contains(a), let b = val(i + 1), (10...19).contains(b) { out.append(String(a * 100 + b)); i += 2; continue }
            let p = twoDigit(i) ?? (a, 1)
            out.append(String(p.0)); i += p.1
        }
        return out.joined(separator: " ")
    }
    /// Fixes how speech-to-text writes gym numbers, before anything else reads them:
    /// "1:35" → 135 (dictation writes "one thirty five" as a time), "1 35 for 8" → 135 for 8,
    /// "2,000 meters" → 2000, "62,5 kg" → 62.5 kg, "50s" / "30's" → 50 / 30, "fly's" → flys, curly ’ → '.
    /// Gym words the iPhone often mishears in a noisy gym ("10 wraps walnut set" = "10 reps warm up set").
    /// Applied to everything said, before logging, the smart voice and the warm-up check.
    static func fixHeard(_ raw: String) -> String {
        var t = raw
        // "10 wraps", "8 raps", "12 reaps", "10 rips" right after a number are reps.
        t = RX.replace("(?i)\\b(\\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty)\\s+(?:wraps?|raps?|reaps?|rips|wreps?|ribs|rafts?)\\b", in: t, with: "$1 reps")
        // "3 sex of 10", "4 sects" are sets; "135 pounce" is pounds; "60 kilo's" is kilos.
        t = RX.replace("(?i)\\b(\\d+|one|two|three|four|five|six)\\s+(?:sex|sects|setts|sits)\\b", in: t, with: "$1 sets")
        t = RX.replace("(?i)\\b(\\d+)\\s+(?:pounce|pounts|pound's|pins)\\b", in: t, with: "$1 pounds")
        t = RX.replace("(?i)\\b(\\d+)\\s+(?:kilo's|keylows|kilowatts)\\b", in: t, with: "$1 kilos")
        // "walnut set", "worm up", "warm out", "war mup" are a warm-up.
        t = RX.replace("(?i)\\b(?:walnuts?|wall ?nuts?|worm ?ups?|warm ?outs?|war mup|warmup)\\b", in: t, with: "warm up")
        return t
    }

    static func normalize(_ raw: String) -> String {
        var t = fixHeard(raw).replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
        // "1:35 for 8" is 135. A bare "1:30" is left alone: it may be a time (plank, treadmill).
        t = RX.replace("\\b([1-9]):([0-5]\\d)\\b(?=\\s*(?:for|x|by|lbs?|pounds?|kgs?|kilos?)\\b)", in: t, with: "$1$2")
        // Any other clock time is a duration in minutes: "plank 1:30" = 1.5 min, "run 5k 25:30", "bike 1:15:00" = 75 min.
        while let m = RX.match("\\b(\\d{1,2}):([0-5]\\d)(?::([0-5]\\d))?\\b(?!\\s*(?:hours?|hrs?)\\b)(?:\\s*(?:minutes?|mins?)\\b)?", t), let r = t.range(of: m[0]) {
            let a = Double(m[1]) ?? 0, b = Double(m[2]) ?? 0, c = Double(m[3]) ?? 0
            let mins = m[3].isEmpty ? a + b / 60 : a * 60 + b + c / 60
            let txt = mins == mins.rounded() ? String(Int(mins)) : String(format: "%.2f", mins).replacingOccurrences(of: "0$", with: "", options: .regularExpression)
            t.replaceSubrange(r, with: txt + " minutes")
        }
        t = RX.replace("(\\d),(\\d{3})\\b", in: t, with: "$1$2")
        t = RX.replace("(\\d),(\\d)(?=\\s*(?:kg|kilo|lb|pound|for|x|by)\\b|\\s*$)", in: t, with: "$1.$2")
        // "1 35 for 8" is 135, but not "set 1 45" (set number 1) and not "2 30s" (two 30 lb dumbbells): done before "30s" loses its s.
        t = RX.replace("(?<!set )(?<!sets )(?<!number )(?<!round )\\b([1-4]) ([2-9]\\d)\\b(?=\\s*(?:for|x|by|lbs?|pounds?|kgs?|kilos?)\\b)", in: t, with: "$1$2")
        t = RX.replace("([a-zA-Z])'s\\b", in: t, with: "$1s")
        t = RX.replace("\\b(\\d+)'?s\\b", in: t, with: "$1")
        return t
    }

    static let ordinals: [String: Int] = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6]
    static let filler = "\\b(i|i've|ive|just|did|do|done|doing|my|a|an|the|of|at|with|for|on|um|uh|okay|ok|so|now|today|sets?|reps?|pounds?|lbs?|kgs?|x|each|number|bodyweight|body weight|went|made|got|then|after|that|those|in|minutes?|mins?|km|miles?|another|again|more|same|meters?|metres?|dumbbells)\\b"

    static func chunk(_ raw: String, defaultUnit: WeightUnit, resolve: (String) -> String?) -> LoggedItem? {
        var t = " " + raw.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "#", with: " ") + " "
        t = RX.replace("[!?]", in: t, with: " ")
        t = digits(t)
        var it = LoggedItem()
        func cut(_ s: String) { if let r = t.range(of: s) { t.replaceSubrange(r, with: " ") } }
        // "bar only", "empty bar", "just the bar": the 45 lb (20 kg) bar.
        if let m = RX.match("\\b(bar only|empty bar|just the bar|only the bar)\\b", t) {
            it.weight = defaultUnit == .kg ? 20 : 45; it.unit = defaultUnit; cut(m[0])
        }
        // "2 plates" = two 45s a side on a 45 bar (225 lb), or 20s on a 20 kg bar.
        if let m = RX.match("\\b(\\d)\\s*plates?\\b", t), let n = Double(m[1]) {
            it.weight = defaultUnit == .kg ? 20 + 40 * n : 45 + 90 * n; it.unit = defaultUnit; cut(m[0])
        }
        // Cardio: hours / minutes / seconds and km / miles.
        var mins: Double? = nil
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:hours?|hrs?)\\b", t) { mins = (Double(m[1]) ?? 0) * 60; cut(m[0]) }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:minutes?|mins?)\\b", t) { mins = (mins ?? 0) + (Double(m[1]) ?? 0); cut(m[0]) }
        if let m = RX.match("(\\d+)\\s*(?:seconds?|secs?)\\b", t) { mins = (mins ?? 0) + ((Double(m[1]) ?? 0) / 6).rounded() / 10; cut(m[0]) }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:km|kms|kilometers?|kilometres?|k)\\b", t) { it.distance = Double(m[1]); it.distanceUnit = "km"; cut(m[0]) }
        if let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:miles?|mi)\\b", t) { it.distance = Double(m[1]); it.distanceUnit = "mi"; cut(m[0]) }
        // "rowing 2000 meters" → 2 km.
        if it.distance == nil, let m = RX.match("(\\d+(?:\\.\\d+)?)\\s*(?:m|meters?|metres?)\\b", t), let v = Double(m[1]) {
            it.distance = (v / 1000 * 100).rounded() / 100; it.distanceUnit = "km"; cut(m[0])
        }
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
            else if it.sets == nil, it.setNumber == nil, v <= 10 { it.sets = Int(v); it.guessedSets = true }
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
        let cleaned = RX.replace("(?i)\\b(rest(ed|ing)?|break|breather)\\b(?:[^,.;\\n]|\\.(?=\\d))*?(?=\\bthen\\b|\\band\\b|[,;\\n]|\\.(?!\\d)|$)", in: normalize(text), with: " ")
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
        // Numbers with no exercise ("135 for 7"): returned without a name so the caller can use the current exercise.
        if out.isEmpty, let p = pending, p.hasData { out.append(p) }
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
        if b.sets != nil { a.guessedSets = b.guessedSets }
        a.reps = b.reps ?? a.reps
        a.weight = b.weight ?? a.weight
        a.unit = b.unit ?? a.unit
        a.minutes = b.minutes ?? a.minutes
        a.distance = b.distance ?? a.distance
        a.distanceUnit = b.distanceUnit ?? a.distanceUnit
    }
}
