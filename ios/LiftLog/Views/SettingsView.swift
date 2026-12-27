import AppIntents
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false   // shown from inside this sheet (a sheet can't open another from the root)
    @AppStorage("heightIn") private var heightIn = 0
    @AppStorage("bodyWeight") private var bodyWeight = 0.0
    @AppStorage("handsFreeMic") private var handsFree = true
    @AppStorage("aiConsent") private var aiConsentReal = ""
    @AppStorage("aiConsent.preview") private var aiConsentPreview = ""
    private var aiConsent: String {
        get { previewNewUser ? aiConsentPreview : aiConsentReal }
        nonmutating set { if previewNewUser { aiConsentPreview = newValue } else { aiConsentReal = newValue } }
    }
    @AppStorage("previewNewUser") private var previewNewUser = false
    @AppStorage("weekGoal") private var weekGoal = 3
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
                if ProStore.isTestBuild {
                    Section {
                        Toggle("Preview as a new user", isOn: Binding(get: { previewNewUser }, set: { previewNewUser = $0; dismiss() }))
                    } header: { Text("Test build") } footer: {
                        Text("Shows the welcome screens and the empty app a new user sees, on a separate blank copy. Anything you log while previewing is thrown away. Your real workouts aren't touched.")
                    }
                }
                if ProStore.isTestBuild {
                    VoiceLogSection()
                }
                Section {
                    Picker("Units", selection: $store.unit) { Text("Pounds (lb)").tag(WeightUnit.lb); Text("Kilograms (kg)").tag(WeightUnit.kg) }
                    Stepper("Weekly goal: \(weekGoal) day\(weekGoal == 1 ? "" : "s")", value: $weekGoal, in: 1...7)
                } header: { Text("You") } footer: { Text("Days you want to train each week. Your streak counts weeks in a row at this goal.") }
                Section {
                    Picker("How to progress", selection: $store.defaultStyle) { ForEach(ProgressionStyle.allCases) { Text($0.label).tag($0) } }
                } footer: { Text("You can also set this per lift, or just say “for curls I only want to add reps”.") }
                Section {
                    Toggle("Smart voice (AI)", isOn: Binding(get: { aiConsent == "yes" }, set: { aiConsent = $0 ? "yes" : "no" }))
                    Toggle("Hands-free mic", isOn: $handsFree)
                    Picker("Speak replies", selection: $speak) { ForEach(Speaker.Mode.allCases) { Text($0.label).tag($0.rawValue) } }
                } header: { Text("Voice") } footer: {
                    Text((handsFree ? "One tap: the app listens by itself. Less accurate than the iPhone keyboard's mic."
                                    : "The green mic opens the iPhone keyboard so you can use its mic, the most accurate. Turn on for one-tap listening.")
                         + " GymTalk can read its answers out loud so you don't need to look at your phone."
                         + (aiConsent == "yes" ? " Smart voice sends what you say, and the workout history needed to answer, to Anthropic's Claude AI." : " Smart voice is off: simple mode understands plain sets like “bench 3 sets of 10 at 135”."))
                }
                Section {
                    Text("Say “Hey Siri, log a set in GymTalk”, then tell it your set. It's logged and Siri answers out loud, even with your phone in your pocket.")
                    ShortcutsLink()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Back Tap: tap the back of your iPhone twice and just talk.").font(.subheadline.weight(.semibold))
                        Text("1. Open the Shortcuts app, tap +.\n2. Add “Dictate Text”, then GymTalk’s “Log a set”, then “Speak Text”.\n3. In Log a set, set “What did you do?” to Dictated Text.\n4. Settings → Accessibility → Touch → Back Tap → Double Tap → your shortcut.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text(pro.unlocked(finishedWorkouts: store.finishedWorkouts.count) ? "Siri and Back Tap" : "Siri and Back Tap · Pro") }
                Section("GymTalk Pro") {
                    if ProStore.isTestBuild && !pro.purchased { Label("Test build: Pro features are on", systemImage: "hammer.fill").foregroundStyle(Color.okGreen) }
                    else if pro.isPro {
                        Label("Pro is on. Thank you!", systemImage: "checkmark.seal.fill").foregroundStyle(Color.okGreen)
                        Link("Manage subscription", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
                    }
                    else {
                        Button("Get Pro (\(pro.priceLine))") { showPaywall = true }
                        let trial = pro.trialLeft(finishedWorkouts: store.finishedWorkouts.count)
                        if trial > 0 {
                            Text("Free trial: everything in Pro for your next \(trial) workout\(trial == 1 ? "" : "s"). Logging and your history stay free after that.").foregroundStyle(.secondary)
                        } else {
                            Text("Free plan: logging and your whole history. \(pro.aiTurnsLeft) of \(ProStore.freeAITurnsPerDay) smart voice logs left today; a workout in progress is never cut off.").foregroundStyle(.secondary)
                        }
                    }
                    if !pro.isPro { Button("Restore purchase") { Task { await pro.restore() } } }
                    if let m = pro.message { Text(m).foregroundStyle(.secondary) }
                }
                Section("Sync") {
                    Label(cloudNote ?? "Synced with iCloud.", systemImage: cloudNote == nil ? "checkmark.icloud" : "icloud.slash")
                        .foregroundStyle(cloudNote == nil ? Color.primary : Color.secondary)
                }
                if !previewNewUser {
                Section {
                    if ProStore.isTestBuild { Button("Import from the web version") { showImport = true } }
                    ShareLink(item: Backup.export(store), preview: SharePreview("GymTalk backup")) { Text("Export backup") }
                } footer: { Text("A backup is also saved by itself every week in the Files app: On My iPhone › GymTalk.") }
                Section {
                    Link("Privacy policy", destination: privacyURL)
                    Button("Delete all my data", role: .destructive) { confirmErase = true }
                }
                }
                if let message { Section { Text(message).foregroundStyle(.secondary) } }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showPaywall) { PaywallView().environment(pro) }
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
                        if let n = Backup.importClaude(text, into: store) { done(n); dismiss() } else { error = "That doesn't look like a GymTalk backup file." }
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
            if let m = e.minutes { d["min"] = m }; if let x = e.distance { d["dist"] = x; d["du"] = e.distanceUnit ?? "km" }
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
        // Damaged numbers (not finite, or absurdly large) are treated as missing or out of range, never crash.
        func num(_ v: Any?) -> Double? { guard let d = (v as? NSNumber)?.doubleValue, d.isFinite, abs(d) < 1e13 else { return nil }; return d }
        func int(_ v: Any?) -> Int? { num(v).map { abs($0) < 1_000_000 ? Int($0) : 1_000_000 } }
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
            // Skip damaged rows (out-of-range numbers) instead of importing them.
            var check = LoggedItem(exercise: ex, sets: int(d["sets"]), reps: int(d["reps"]), weight: num(d["w"]),
                                   unit: WeightUnit(rawValue: d["unit"] as? String ?? ""))
            check.minutes = num(d["min"]); check.distance = num(d["dist"])
            if LiftStore.rangeProblem(check) != nil { continue }
            let date = Date(timeIntervalSince1970: ts / 1000)
            if existing.contains("\(ex)|\(Int(date.timeIntervalSince1970))") { continue }
            let wid = d["wid"] as? String ?? "day-" + date.formatted(.iso8601.year().month().day())
            let w = byKey[wid] ?? { let n = Workout(start: date); n.end = date.addingTimeInterval(3600); byKey[wid] = n; return n }()
            if !used.contains(wid) { ctx.insert(w); used.insert(wid) }
            w.start = min(w.start, date)
            let e = SetEntry(exercise: ex, date: date, isWarmup: (d["type"] as? String) == "warmup", sets: int(d["sets"]) ?? 1,
                             reps: int(d["reps"]), weight: num(d["w"]), unit: WeightUnit(rawValue: d["unit"] as? String ?? "") ?? store.unit,
                             setNumber: int(d["setNo"]))
            if let m = num(d["min"]), m > 0 { e.minutes = m }
            if let x = num(d["dist"]), x > 0 { e.distance = x; e.distanceUnit = (d["du"] as? String) == "mi" ? "mi" : "km" }
            if e.isCardio { e.weight = nil; e.reps = nil; e.sets = 1; e.isWarmup = false }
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
        // "Delete all my data" means all of it: the weekly backup files and the saved recent questions too.
        store.clearUndo()
        UserDefaults.standard.removeObject(forKey: "recent")
        AppModel.shared.assistant.clearRecent()
        if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
           let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files where f.lastPathComponent.hasPrefix("GymTalk backup ") || f.lastPathComponent.hasPrefix("Lift Log backup ") { try? FileManager.default.removeItem(at: f) }
        }
        UserDefaults.standard.removeObject(forKey: "lastAutoBackup")
    }
}

struct OnboardingView: View {
    @Environment(LiftStore.self) private var store
    var done: () -> Void

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            Image(systemName: "dumbbell.fill").font(.system(size: 44)).foregroundStyle(Color.okGreen)
            Text("GymTalk").font(.largeTitle.bold())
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
        HStack(spacing: 14) { Image(systemName: icon).foregroundStyle(Color.okGreen).frame(width: 28); Text(text) }
    }
}


/// Testers send what the phone heard next to what they corrected it to, so the app can learn the words it gets wrong.
struct VoiceLogSection: View {
    @State private var count = VoiceLog.shared.entries.count
    @State private var fixed = VoiceLog.shared.correctedCount
    @State private var confirmClear = false

    var body: some View {
        Section {
            ShareLink(item: VoiceLog.shared.exportURL(), preview: SharePreview("GymTalk voice log")) {
                Label("Send voice log", systemImage: "square.and.arrow.up")
            }
            .disabled(count == 0)
            if count > 0 {
                Button("Clear voice log", role: .destructive) { confirmClear = true }
            }
        } header: { Text("Help improve voice") } footer: {
            Text(count == 0 ? "As you log by voice, GymTalk keeps a list of what it heard and anything you fixed afterwards. It stays on this phone unless you send it."
                 : "\(count) things said, \(fixed) of them fixed afterwards. This list stays on your phone until you send it. Send it to Gazza by text or email so the app learns the words it gets wrong.")
        }
        .onAppear { count = VoiceLog.shared.entries.count; fixed = VoiceLog.shared.correctedCount }
        .confirmationDialog("Clear the voice log?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { VoiceLog.shared.clear(); count = 0; fixed = 0 }
        }
    }
}
