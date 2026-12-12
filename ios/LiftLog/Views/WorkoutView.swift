import SwiftData
import SwiftUI

struct MainTabs: View {
    var body: some View {
        TabView {
            NavigationStack { WorkoutView().withTalkBar() }
                .tabItem { Label("Workout", systemImage: "dumbbell") }
            NavigationStack { HistoryView().withTalkBar() }
                .tabItem { Label("History", systemImage: "calendar") }
            NavigationStack { LiftsView().withTalkBar() }
                .tabItem { Label("Lifts", systemImage: "chart.line.uptrend.xyaxis") }
        }
    }
}

struct WorkoutView: View {
    @Environment(LiftStore.self) private var store
    @Environment(Assistant.self) private var assistant
    @Query(sort: \Workout.start) private var workouts: [Workout]
    @State private var editing: SetEntry?
    @State private var expanded: Set<String> = []
    @State private var showSettings = false

    var body: some View {
        let _ = store.revision
        let active = workouts.last { $0.end == nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let w = active { activeView(w) } else { idleView }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Workout")
        .toolbar {
            if active != nil {
                ToolbarItem(placement: .topBarTrailing) { Button("Finish") { store.finish() }.fontWeight(.semibold) }
            } else {
                ToolbarItem(placement: .topBarTrailing) { Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings") }
            }
        }
        .sheet(item: $editing) { EditSetSheet(entry: $0) }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    @ViewBuilder private func activeView(_ w: Workout) -> some View {
        let es = w.sortedEntries
        let order = uniqueNames(es.reversed())
        HStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(duration(ctx.date.timeIntervalSince(w.start)))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.green.opacity(0.15), in: Capsule())
            }
            NavigationLink { WorkoutDetailView(workout: w) } label: {
                HStack(spacing: 6) {
                    Text(store.title(w)).font(.headline).lineLimit(1)
                    if w.isLight { LightTag() }
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            Spacer()
        }
        if order.isEmpty {
            Text("Tap the mic and say your first set, like “bench press, 10 reps at 135”.")
                .foregroundStyle(.secondary).padding(20).frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        ForEach(Array(order.enumerated()), id: \.element) { i, ex in
            let today = es.filter { $0.exercise == ex }
            if i == 0 || expanded.contains(ex) {
                let focused = store.focus == ex
                VStack(alignment: .leading, spacing: 10) {
                    Button { store.focus = focused ? nil : ex } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(ex).font(.headline).foregroundStyle(.primary)
                            Spacer()
                            Text(focused ? "Talking about this" : "Tap to edit by voice")
                                .font(.caption.weight(focused ? .semibold : .regular)).foregroundStyle(focused ? Color.green : Color.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Then tap the mic and say the change")
                    FlowLayout { ForEach(today) { e in Button { editing = e } label: { SetChip(entry: e) }.buttonStyle(.plain) } }
                    TargetLines(exercise: ex, today: today, workout: w)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                .overlay { if focused { RoundedRectangle(cornerRadius: 16).stroke(Color.green, lineWidth: 2) } }
            } else {
                Button { expanded.insert(ex); store.focus = ex } label: {
                    HStack {
                        Text(ex).font(.headline).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 12)
                        Text(Progress.compact(today)).foregroundStyle(.secondary).lineLimit(1).fixedSize().layoutPriority(1)
                    }
                    .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var idleView: some View {
        let done = store.finishedWorkouts
        if done.isEmpty {
            // First run only: say what the app is for (NN/g: lead with what it does).
            Text("Say your sets. Beat last time.").font(.title3).foregroundStyle(.secondary).padding(.top, -8)
        }
        if let last = done.last {
            Text("Last time").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            NavigationLink { WorkoutDetailView(workout: last) } label: { WorkoutCard(workout: last) }.buttonStyle(.plain)
        }
        // Examples teach what you can say; they step aside once someone has a few workouts.
        if done.count < 3 {
            let ex = examples(hasHistory: !done.isEmpty)
            Text("Try saying").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(ex.enumerated()), id: \.offset) { i, e in
                    Button {
                        // A question runs straight away; a logging example goes into the typing box to edit,
                        // so a made-up set is never saved.
                        if e.ask && e.ready { Task { await assistant.send(e.text) } } else { assistant.draft = e.text }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "text.bubble").font(.footnote.weight(.semibold)).foregroundStyle(.green)
                                .frame(width: 28, height: 28).background(Color.green.opacity(0.15), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text("“\(e.text)”").foregroundStyle(.primary).multilineTextAlignment(.leading)
                                if !e.ready { Text("After your first workout").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .disabled(!e.ready)
                    if i < ex.count - 1 { Divider().padding(.leading, 56) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            Text("Say it your way. These are just examples.").font(.footnote).foregroundStyle(.secondary)
        }
        Button("Start workout") { store.startWorkout() }
            .font(.body.weight(.semibold)).foregroundStyle(.green)
            .frame(maxWidth: .infinity).padding(.top, 6)
            .accessibilityHint("Starts the workout clock before your first set")
    }

    /// First run: logging first (there is nothing to look up yet). With history: the notebook question first.
    private func examples(hasHistory: Bool) -> [(text: String, ask: Bool, ready: Bool)] {
        let u = store.unit.rawValue
        let kg = u == "kg"
        let a = kg ? "60" : "135", b = kg ? "100" : "225", c = kg ? "62.5" : "140"
        let ask = "What did I do on bench last time?"
        if hasHistory {
            return [(ask, true, true), ("Bench press, 10 reps at \(c) \(u)", false, true), ("Squat, 3 sets of 5 at \(b) \(u)", false, true)]
        }
        return [("Bench press, 10 reps at \(a) \(u)", false, true), ("Squat, 3 sets of 5 at \(b) \(u)", false, true), (ask, true, false)]
    }

    private func duration(_ s: TimeInterval) -> String {
        let m = max(1, Int(s / 60)); return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }
}

struct WorkoutCard: View {
    @Environment(LiftStore.self) private var store
    let workout: Workout
    var body: some View {
        let es = workout.sortedEntries
        let names = uniqueNames(es)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(store.title(workout)).font(.headline)
                if workout.isLight { LightTag() }
                Spacer()
                Text(store.day(workout.start)).foregroundStyle(.secondary)
            }
            ForEach(names.prefix(5), id: \.self) { n in
                HStack {
                    Text(n).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(Progress.compact(es.filter { $0.exercise == n })).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                }
                .font(.subheadline)
            }
            if names.count > 5 { Text("+\(names.count - 5) more").font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct LightTag: View {
    var body: some View {
        Text("Light").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2).background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Exercise names in first-seen order.
func uniqueNames<S: Sequence>(_ es: S) -> [String] where S.Element == SetEntry {
    var out: [String] = []
    for e in es where !out.contains(e.exercise) { out.append(e.exercise) }
    return out
}
