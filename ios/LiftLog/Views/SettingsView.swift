import AppIntents
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @AppStorage("heightIn") private var heightIn = 0
    @AppStorage("bodyWeight") private var bodyWeight = 0.0
    @AppStorage("handsFreeMic") private var handsFree = false
    @AppStorage("speakReplies") private var speak = Speaker.Mode.headphones.rawValue
    @State private var cloudNote: String?
    @State private var showImport = false
    @State private var confirmErase = false
    @State private var message: String?

    /// LLPrivacyURL can be empty when the build variable is unset; never force-unwrap it.
    private var privacyURL: URL {
        let s = Bundle.main.object(forInfoDictionaryKey: "LLPrivacyURL") as? String ?? ""
        if let u = URL(string: s), u.scheme != nil { return u }
        return URL(string: "https://example.com/privacy")!
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section("You") {
                    Picker("Units", selection: $store.unit) { Text("Pounds (lb)").tag(WeightUnit.lb); Text("Kilograms (kg)").tag(WeightUnit.kg) }
                    Stepper("Height: \(heightIn == 0 ? "–" : "\(heightIn / 12)′ \(heightIn % 12)″")", value: $heightIn, in: 0...96)
                    HStack {
                        Text("Body weight")
                        TextField("–", value: $bodyWeight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        Text(store.unit.rawValue).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Picker("How to progress", selection: $store.defaultStyle) { ForEach(ProgressionStyle.allCases) { Text($0.label).tag($0) } }
                } footer: { Text("You can also set this per lift, or just say “for curls I only want to add reps”.") }
                Section {
                    Toggle("Hands-free mic", isOn: $handsFree)
                    Picker("Speak replies", selection: $speak) { ForEach(Speaker.Mode.allCases) { Text($0.label).tag($0.rawValue) } }
                } header: { Text("Voice") } footer: {
                    Text((handsFree ? "One tap: the app listens by itself. Less accurate than the iPhone keyboard's mic."
                                    : "The green mic opens the iPhone keyboard so you can use its mic, the most accurate. Turn on for one-tap listening.")
                         + " Lift Log can read its answers out loud so you don't need to look at your phone.")
                }
                Section {
                    Text("Say “Hey Siri, log a set in Lift Log”, then tell it your set. It's logged and Siri answers out loud, even with your phone in your pocket.")
                    ShortcutsLink()
                    Text("No-hands option: Settings → Accessibility → Touch → Back Tap → Double Tap → Log a set. Then tap the back of your iPhone twice and talk.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Siri and Back Tap") }
                Section("Lift Log Pro") {
                    if ProStore.isTestBuild && !pro.purchased { Label("Test build: Pro features are on", systemImage: "hammer.fill").foregroundStyle(.green) }
                    else if pro.isPro { Label("Pro unlocked. Thank you!", systemImage: "checkmark.seal.fill").foregroundStyle(.green) }
                    else {
                        Button("Unlock Pro (\(pro.price))") { pro.showPaywall = true }
                        let trial = pro.trialLeft(finishedWorkouts: store.finishedWorkouts.count)
                        if trial > 0 {
                            Text("Free trial: unlimited smart messages for your next \(trial) workout\(trial == 1 ? "" : "s"). Then \(ProStore.freeAITurnsPerDay) a day.").foregroundStyle(.secondary)
                        } else {
                            Text("Free today: \(pro.aiTurnsLeft) of \(ProStore.freeAITurnsPerDay) smart messages left. A workout in progress is never cut off.").foregroundStyle(.secondary)
                        }
                    }
                    Button("Restore purchase") { Task { await pro.restore() } }
                    if let m = pro.message { Text(m).foregroundStyle(.secondary) }
                }
                Section("Sync") {
                    Label(cloudNote ?? "Synced with iCloud.", systemImage: cloudNote == nil ? "checkmark.icloud" : "icloud.slash")
                        .foregroundStyle(cloudNote == nil ? Color.primary : Color.secondary)
                }
                Section {
                    Button("Import from Lift Log (Claude version)") { showImport = true }
                    ShareLink(item: Backup.export(store), preview: SharePreview("Lift Log backup")) { Text("Export backup") }
                } footer: { Text("In the Claude version: Settings → Copy backup, then paste it here.") }
                Section {
                    Link("Privacy policy", destination: privacyURL)
                    Button("Delete all my data", role: .destructive) { confirmErase = true }
                }
                if let message { Section { Text(message).foregroundStyle(.secondary) } }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() }.fontWeight(.semibold) }
            .task { cloudNote = await CloudStatus.check() }
            .sheet(isPresented: $showImport) { ImportView { n in message = "Imported \(n) sets." } }
            .confirmationDialog("Delete every workout on this iPhone and in iCloud? This can't be undone.", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Delete all data", role: .destructive) { Backup.eraseAll(store); message = "All data deleted." }
            }
        }
    }
}

struct ImportView: View {
    @Environment(LiftStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var done: (Int) -> Void
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text).font(.system(.footnote, design: .monospaced)).frame(minHeight: 200)
                } header: { Text("Paste your backup") } footer: { Text(error ?? "Sets you already have are skipped, so importing twice is safe.").foregroundStyle(error == nil ? Color.secondary : Color.red) }
            }
            .navigationTitle("Import").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        if let n = Backup.importClaude(text, into: store) { done(n); dismiss() } else { error = "That doesn't look like a Lift Log backup." }
                    }
                    .disabled(text.isEmpty)
                }
            }
        }
    }
}

/// Reads and writes the same JSON format as the Claude version's "Copy backup".
enum Backup {
    @MainActor
    static func export(_ store: LiftStore) -> String {
        let ws = store.workouts()
        var entries: [[String: Any]] = []
        for w in ws { for e in w.sortedEntries {
            var d: [String: Any] = ["kind": "e", "id": e.id.uuidString, "ts": Int(e.date.timeIntervalSince1970 * 1000), "ex": e.exercise,
                                    "wid": w.id.uuidString, "type": e.isWarmup ? "warmup" : "work", "sets": e.sets, "unit": e.unit.rawValue]
            if let r = e.reps { d["reps"] = r }; if let x = e.weight { d["w"] = x }; if let n = e.setNumber { d["setNo"] = n }
            entries.append(d)
        } }
        let workouts: [[String: Any]] = ws.map { w in
            var d: [String: Any] = ["kind": "w", "id": w.id.uuidString, "start": Int(w.start.timeIntervalSince1970 * 1000), "light": w.isLight]
            if let e = w.end { d["end"] = Int(e.timeIntervalSince1970 * 1000) }
            return d
        }
        var aliases: [String: String] = [:], groups: [String: String] = [:], prog: [String: String] = [:]
        for i in store.infos() { for a in i.aliases { aliases[a] = i.name }; groups[i.name] = i.groupRaw; if let p = i.progressionRaw { prog[i.name] = p } }
        let all: [String: Any] = ["unit": store.unit.rawValue, "progDefault": store.defaultStyle.rawValue, "aliases": aliases, "groups": groups,
                                  "prog": prog, "workouts": workouts, "entries": entries]
        return (try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// Returns the number of sets imported, or nil if the text isn't a backup.
    @MainActor
    static func importClaude(_ text: String, into store: LiftStore) -> Int? {
        guard let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["entries"] as? [[String: Any]] else { return nil }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        let ctx = store.context
        let existing = Set(store.allEntries().map { "\($0.exercise)|\(Int($0.date.timeIntervalSince1970))" })
        var byKey: [String: Workout] = [:]
        for w in (root["workouts"] as? [[String: Any]] ?? []) {
            guard let id = w["id"] as? String, let s = num(w["start"]) else { continue }
            let wk = Workout(start: Date(timeIntervalSince1970: s / 1000))
            wk.end = num(w["end"]).map { Date(timeIntervalSince1970: $0 / 1000) } ?? wk.start.addingTimeInterval(3600)
            wk.isLight = w["light"] as? Bool ?? false
            byKey[id] = wk
        }
        var used: Set<String> = []
        var count = 0
        for d in entries {
            guard let ex = d["ex"] as? String, !ex.isEmpty, let ts = num(d["ts"]) else { continue }
            let date = Date(timeIntervalSince1970: ts / 1000)
            if existing.contains("\(ex)|\(Int(date.timeIntervalSince1970))") { continue }
            let wid = d["wid"] as? String ?? "day-" + date.formatted(.iso8601.year().month().day())
            let w = byKey[wid] ?? { let n = Workout(start: date); n.end = date.addingTimeInterval(3600); byKey[wid] = n; return n }()
            if !used.contains(wid) { ctx.insert(w); used.insert(wid) }
            w.start = min(w.start, date)
            let e = SetEntry(exercise: ex, date: date, isWarmup: (d["type"] as? String) == "warmup", sets: Int(num(d["sets"]) ?? 1),
                             reps: num(d["reps"]).map { Int($0) }, weight: num(d["w"]), unit: WeightUnit(rawValue: d["unit"] as? String ?? "") ?? store.unit,
                             setNumber: num(d["setNo"]).map { Int($0) })
            ctx.insert(e); e.workout = w
            count += 1
        }
        let groups = root["groups"] as? [String: String] ?? [:], prog = root["prog"] as? [String: String] ?? [:]
        var infos = Dictionary(store.infos().map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for name in Set(entries.compactMap { $0["ex"] as? String }) where infos[name] == nil {
            let i = ExerciseInfo(name: name, group: MuscleGroup(rawValue: groups[name] ?? "") ?? Exercises.defaultGroup(for: name))
            i.progressionRaw = prog[name]; ctx.insert(i); infos[name] = i
        }
        for (k, name) in root["aliases"] as? [String: String] ?? [:] {
            if let i = infos[name], !i.aliases.contains(k) { i.aliases.append(k) }
        }
        store.save()
        return count
    }

    @MainActor
    static func eraseAll(_ store: LiftStore) {
        for e in store.allEntries() { store.context.delete(e) }
        for w in store.workouts() { store.context.delete(w) }
        for i in store.infos() { store.context.delete(i) }
        store.save()
    }
}

struct OnboardingView: View {
    @Environment(LiftStore.self) private var store
    var done: () -> Void

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            Image(systemName: "dumbbell.fill").font(.system(size: 44)).foregroundStyle(.green)
            Text("Lift Log").font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 14) {
                row("mic.fill", "Tap the mic and say what you lifted.")
                row("clock.arrow.circlepath", "Ask what you did last time, any time.")
                row("arrow.up.right", "Get today's target to keep progressing.")
            }
            Picker("Units", selection: $store.unit) { Text("Pounds").tag(WeightUnit.lb); Text("Kilograms").tag(WeightUnit.kg) }
                .pickerStyle(.segmented)
            Spacer()
            Button(action: done) { Text("Start").font(.title3.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 56) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).tint(.green)
            Text("No account needed. Your workouts stay in your iCloud.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
        .padding(24)
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) { Image(systemName: icon).foregroundStyle(.green).frame(width: 28); Text(text) }
    }
}
