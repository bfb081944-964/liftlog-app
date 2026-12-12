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
            Text("Tap the mic and say your first set, like “bench press, 3 sets of 10 at 135”.")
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
        if let last = store.finishedWorkouts.last {
            Text("Last time").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            NavigationLink { WorkoutDetailView(workout: last) } label: { WorkoutCard(workout: last) }.buttonStyle(.plain)
        }
        // Examples teach what you can say; they step aside once someone has a few workouts.
        if store.finishedWorkouts.count < 3 {
            Text("Try saying").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(Self.examples.enumerated()), id: \.offset) { i, ex in
                    Button {
                        // A logging example goes into the typing box to edit (never logs a made-up set);
                        // the question runs straight away.
                        if ex.ask { Task { await assistant.send(ex.text) } } else { assistant.draft = ex.text }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: ex.ask ? "questionmark" : "mic.fill").font(.caption.weight(.semibold)).foregroundStyle(.green)
                                .frame(width: 28, height: 28).background(Color.green.opacity(0.15), in: Circle())
                            Text("“\(ex.text)”").foregroundStyle(.primary).multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    if i < Self.examples.count - 1 { Divider().padding(.leading, 56) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            Text("Say it your way. These are just examples.").font(.footnote).foregroundStyle(.secondary)
        }
        Button("Start timer now") { store.startWorkout() }
            .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            .frame(maxWidth: .infinity).padding(.top, 4)
            .accessibilityHint("Starts the workout clock before your first set")
    }

    private static let examples: [(text: String, ask: Bool)] = [
        ("Bench press, 3 sets of 10 at 135", false),
        ("Squat 5 reps at 225", false),
        ("What did I do on bench last time?", true)
    ]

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
