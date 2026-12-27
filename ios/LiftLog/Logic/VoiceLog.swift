import Foundation

/// A private log of what the phone heard and what the person changed it to afterwards.
/// It stays on the phone. Testers can send it from Settings so the app can learn the words it gets wrong.
@MainActor
final class VoiceLog {
    static let shared = VoiceLog()

    struct Entry: Codable {
        var date: Date
        var heard: String
        var route: String           // phone (instant) / simple / smart (AI)
        var reply: String
        var setIDs: [UUID]
        var saved: [String]         // what was logged, e.g. "Bench press 135 × 8 lb"
        var fixedWords: String?     // they tapped Fix words and sent this instead
        var undone = false          // they undid it
        var changedTo: [String] = []  // sets from this turn they later edited ("→ Bench press 145 × 8 lb") or deleted
    }

    private(set) var entries: [Entry] = []
    private var pendingFix: (index: Int, at: Date)?
    private let max = 600
    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("voicelog.json")
    }()

    private init() {
        if let d = try? Data(contentsOf: url), let e = try? JSONDecoder().decode([Entry].self, from: d) { entries = e }
    }

    private func save() {
        if entries.count > max { entries.removeFirst(entries.count - max) }
        if let d = try? JSONEncoder().encode(entries) { try? d.write(to: url, options: [.atomic, .completeFileProtection]) }
    }

    /// One thing said, and what came of it.
    func add(heard: String, route: String, reply: String, setIDs: [UUID], saved: [String]) {
        // The words typed after "Fix words" are the correction of the turn before.
        if let p = pendingFix, entries.indices.contains(p.index), p.at > Date.now.addingTimeInterval(-180) { entries[p.index].fixedWords = heard }
        pendingFix = nil
        entries.append(Entry(date: .now, heard: heard, route: route, reply: String(reply.prefix(240)), setIDs: setIDs, saved: saved))
        save()
    }

    /// "Fix words" on the reply just shown: the next thing sent is what they meant.
    func fixingLast() { if !entries.isEmpty { pendingFix = (entries.count - 1, .now) } }
    func cancelFix() { pendingFix = nil }

    /// A set logged by voice was undone, edited or deleted later.
    func setUndone(_ id: UUID) {
        guard let i = index(of: id) else { return }
        entries[i].undone = true; save()
    }
    func setChanged(_ id: UUID, to text: String) {
        guard let i = index(of: id) else { return }
        entries[i].changedTo.append(text); save()
    }

    /// Only recent turns: an edit weeks later is a different story, not a misheard word.
    private func index(of id: UUID) -> Int? {
        guard let i = entries.lastIndex(where: { $0.setIDs.contains(id) }),
              entries[i].date > Date.now.addingTimeInterval(-6 * 3600) else { return nil }
        return i
    }

    func clear() { entries = []; pendingFix = nil; save() }

    var correctedCount: Int { entries.filter { $0.fixedWords != nil || $0.undone || !$0.changedTo.isEmpty }.count }

    /// A spreadsheet-ready file, corrected turns marked, to share from Settings.
    func exportURL() -> URL {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"").replacingOccurrences(of: "\n", with: " / ") + "\"" }
        let f = ISO8601DateFormatter()
        var rows = ["date,corrected,heard,route,saved,fixed_words,undone,changed_to,reply"]
        for e in entries {
            let corrected = e.fixedWords != nil || e.undone || !e.changedTo.isEmpty
            rows.append([f.string(from: e.date), corrected ? "yes" : "", q(e.heard), e.route, q(e.saved.joined(separator: "; ")),
                         q(e.fixedWords ?? ""), e.undone ? "yes" : "", q(e.changedTo.joined(separator: "; ")), q(e.reply)].joined(separator: ","))
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("GymTalk voice log.csv")
        try? rows.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
        return out
    }
}
