import Charts
import SwiftData
import SwiftUI

struct LiftsView: View {
    @Environment(LiftStore.self) private var store
    @Query private var entries: [SetEntry]
    @State private var search = ""
    @State private var group: MuscleGroup?

    var body: some View {
        let _ = store.revision
        let names = Array(Set(entries.map(\.exercise)))
        let used = MuscleGroup.allCases.filter { g in g != .other && names.contains { store.group($0) == g } }
        let latest: [String: Date] = Dictionary(entries.map { ($0.exercise, $0.date) }, uniquingKeysWith: { max($0, $1) })
        let list = names.filter { (search.isEmpty || $0.localizedCaseInsensitiveContains(search)) && (group == nil || store.group($0) == group) }
            .sorted { (latest[$0] ?? .distantPast) > (latest[$1] ?? .distantPast) }
        List {
            if !used.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("All", selected: group == nil) { group = nil }
                        ForEach(used) { g in chip(g.title, selected: group == g) { group = g } }
                    }
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            ForEach(list, id: \.self) { ex in
                NavigationLink { LiftDetailView(exercise: ex) } label: { LiftRow(exercise: ex) }
            }
        }
        .searchable(text: $search, prompt: "Search exercises")
        .overlay {
            if names.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Every exercise you log gets its own page with a chart, your best and what to beat next time.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    SamplePreview(caption: "Your exercises show here after your first workout") { CardBox { SampleTrendChart() } }
                    Spacer()
                }
                .padding(16)
            }
        }
        .navigationTitle("Progress")
    }

    private func chip(_ t: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 34)
                .foregroundStyle(selected ? Color(.systemBackground) : .primary)
                .background(selected ? Color.primary : Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct LiftRow: View {
    @Environment(LiftStore.self) private var store
    let exercise: String
    var body: some View {
        let _ = store.revision
        let ss = store.sessions(exercise)
        let reg = ss.filter { !$0.isLight }
        let last = reg.last ?? ss.last
        let trend = reg.count > 1 ? Progress.compare(reg[reg.count - 1].entries, reg[reg.count - 2].entries) : ""
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise).font(.headline).lineLimit(1)
                Text(last.map { store.day($0.date) } ?? "").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if let last {
                let t = Progress.top(last.entries)
                let topText: String = Progress.isCardio(last.entries) ? Progress.compact(last.entries) : t.weight > 0 ? fmt(t.weight) + " \(t.unit.rawValue)" + (t.maxReps.map { " × \($0)" } ?? "") : (t.maxReps.map { "\($0) reps" } ?? "BW")
                VStack(alignment: .trailing, spacing: 2) {
                    Text(topText)
                        .fontWeight(.semibold).monospacedDigit()
                    if trend.hasPrefix("+") {
                        Text("▲ \(trend)").font(.caption.weight(.semibold)).foregroundStyle(Color.okGreen)
                    }
                }
            }
        }
    }
}

struct LiftDetailView: View {
    /// Weight of the top set, or for cardio the distance (minutes when no distance).
    static func metric(_ es: [SetEntry], cardio: Bool, unit: WeightUnit? = nil) -> Double {
        guard cardio else { return Progress.top(es, in: unit).weight }
        let c = Progress.cardio(es)
        return c.dist > 0 ? c.dist : c.min
    }
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Environment(Assistant.self) private var assistant
    @Environment(\.dismiss) private var dismiss
    let exercise: String
    @State private var mergeName = ""

    var body: some View {
        let _ = store.revision
        let ss = store.sessions(exercise)
        let reg = ss.filter { !$0.isLight }
        let cardio = ss.last.map { Progress.isCardio($0.entries) } ?? false
        let baseUnit = ss.last.map { Progress.unit($0.entries) }
        // Cardio: compare distance in one unit when any session has a distance, otherwise minutes; never mix the two.
        let distUnit = ss.last(where: { Progress.cardio($0.entries).dist > 0 }).map { Progress.cardio($0.entries).unit }
        let metric: ([SetEntry]) -> Double = { es in
            guard cardio else { return Self.metric(es, cardio: false, unit: baseUnit) }
            let c = Progress.cardio(es, in: distUnit)
            return distUnit != nil ? c.dist : c.min
        }
        let best: Double = ss.map { metric($0.entries) }.max() ?? 0
        let bestUnit: String = cardio ? (distUnit ?? "min") : (ss.last.map { Progress.unit($0.entries).rawValue } ?? "")
        let chartTitle: String = Self.chartTitle(cardio: cardio, unit: bestUnit)
        // Same best as the New bests list: the top regular (not light-day) session, shown as "150 lb × 6".
        let bestSession: LiftStore.Session? = reg.max { metric($0.entries) < metric($1.entries) }
        let bestValue: String = Self.bestValue(best: best, unit: bestUnit, text: bestSession.map { Progress.beatText($0.entries) } ?? "")
        let t = store.target(exercise, skip: store.active)
        List {
            Section {
                HStack {
                    stat("Best", bestValue)
                    stat("Sessions", "\(ss.count)")
                    stat("Group", store.group(exercise).title)
                }
            }
            let unlocked = pro.unlocked(finishedWorkouts: store.finishedWorkouts.count)
            chartSection(reg: reg, cardio: cardio, unlocked: unlocked, title: chartTitle, metric: metric)
            if !t.text.isEmpty { Section("Next time") { Text(t.text).foregroundStyle(Color.okGreen).fontWeight(.semibold) } }
            recentSessions(Array(ss.reversed().prefix(5)))
            Section {
                Picker("Muscle group", selection: Binding(get: { store.group(exercise) }, set: { store.setGroup($0, for: exercise) })) {
                    ForEach(MuscleGroup.allCases) { Text($0.title).tag($0) }
                }
            } footer: { Text("Used for workout titles in History and the Muscles this week card.") }
            Section("How to progress") {
                Picker("Progression", selection: Binding(get: { store.info(exercise)?.progression }, set: { store.setStyle($0, for: exercise) })) {
                    Text("Default (\(store.defaultStyle.rawValue))").tag(ProgressionStyle?.none)
                    ForEach(ProgressionStyle.allCases) { Text($0.label).tag(Optional($0)) }
                }
            }
            Section {
                TextField("Same as another lift, or a new name", text: $mergeName)
                Button("Save name") { store.merge(exercise, into: mergeName); dismiss() }.disabled(mergeName.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("Rename or merge") } footer: { Text("Use this if two names are the same exercise. History moves over and the old name is remembered.") }
            Section {
                Button { Task { await assistant.send("What did I do on \(exercise) last time?") } } label: { Label("What did I do last time?", systemImage: "bubble.left") }
            }
        }
        .navigationTitle(exercise)
    }

    /// The chart, a preview of it after one session, or the Pro teaser.
    @ViewBuilder private func chartSection(reg: [LiftStore.Session], cardio: Bool, unlocked: Bool, title: String,
                                           metric: @escaping ([SetEntry]) -> Double) -> some View {
        if reg.count == 1, !cardio {
            Section(title) {
                SamplePreview(caption: "Log \(exercise) once more to see your chart") { SampleTrendChart(plain: true) }
            }
        } else if reg.count > 1, !unlocked {
            Section(title) { ProTeaser(text: "See this exercise's progress chart.") }
        } else if reg.count > 1 {
            let pts: [(date: Date, value: Double)] = reg.suffix(12).map { ($0.date, metric($0.entries)) }
            Section(title) {
                Chart(Array(pts.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Date", p.date), y: .value("Value", p.value)).foregroundStyle(Color.okGreen)
                    PointMark(x: .value("Date", p.date), y: .value("Value", p.value)).foregroundStyle(Color.okGreen)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 180)
            }
        }
    }

    /// The last 5 sessions; tap one to open that whole workout. Its own function keeps body small enough for the compiler.
    @ViewBuilder private func recentSessions(_ list: [LiftStore.Session]) -> some View {
        Section("Recent sessions") {
            ForEach(Array(list.enumerated()), id: \.offset) { _, s in
                NavigationLink { WorkoutDetailView(workout: s.workout) } label: { sessionRow(s) }
            }
        }
    }

    private func sessionRow(_ s: LiftStore.Session) -> some View {
        let when: String = store.day(s.date) + (s.isLight ? " · light day" : "")
        return VStack(alignment: .leading, spacing: 2) {
            Text(Progress.summary(s.entries))
            Text(when).font(.caption).foregroundStyle(.secondary)
        }
    }

    // Built outside body: inline, these made the screen too slow for the compiler to check.
    static func chartTitle(cardio: Bool, unit: String) -> String {
        if !cardio { return "Heaviest work set (" + unit + ")" }
        return unit == "min" ? "Minutes" : "Distance (" + unit + ")"
    }
    static func bestValue(best: Double, unit: String, text: String) -> String {
        if best <= 0 { return "BW" }
        return text.isEmpty ? fmt(best) + " " + unit : text
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading) { Text(label).font(.caption).foregroundStyle(.secondary); Text(value).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
