import StoreKit
import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Query(sort: \Workout.start, order: .reverse) private var workouts: [Workout]

    var body: some View {
        let _ = store.revision
        let all = workouts.filter { $0.end != nil && !($0.entries ?? []).isEmpty }
        // Your whole history is always free: it's your notebook.
        let done = all
        List {
            ForEach(weeks(done), id: \.monday) { wk in
                Section("\(wk.label) · \(wk.days.count) day\(wk.days.count > 1 ? "s" : "")") {
                    // One row per day: a cardio session and a lifting session on the same day read as one day of training.
                    ForEach(wk.days, id: \.first?.id) { ws in
                        NavigationLink {
                            if ws.count == 1 { WorkoutDetailView(workout: ws[0]) } else { DayDetailView(workouts: ws) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(dayTitle(ws)).font(.headline); if ws.contains(where: \.isLight) { LightTag() } }
                                Text(dayDetail(ws)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
        .overlay { if all.isEmpty { ContentUnavailableView("No workouts yet", systemImage: "calendar", description: Text("Finished workouts show up here.")) } }
        .navigationTitle("History")
        .settingsButton()
    }

    private func detail(_ w: Workout) -> String {
        let n = Set(w.sortedEntries.map(\.exercise)).count
        var s = "\(store.day(w.start)) · \(n) exercise\(n > 1 ? "s" : "")"
        if w.end != nil { s += " · " + w.minutesText }
        if w.autoFinished { s += " · ended automatically" }
        return s
    }

    struct Week {
        var label: String
        var monday: Date
        var items: [Workout]
        /// Workouts grouped by calendar day, newest day first (same order as items).
        var days: [[Workout]] {
            var out: [[Workout]] = []
            for w in items {
                if let last = out.last?.first, Calendar.current.isDate(last.start, inSameDayAs: w.start) { out[out.count - 1].append(w) }
                else { out.append([w]) }
            }
            return out
        }
    }

    /// "Shoulders · Cardio": the day's workout titles, each group once.
    private func dayTitle(_ ws: [Workout]) -> String {
        var parts: [String] = []
        for w in ws.reversed() { for p in store.title(w).components(separatedBy: " · ") where !parts.contains(p) { parts.append(p) } }
        return parts.joined(separator: " · ")
    }

    private func dayDetail(_ ws: [Workout]) -> String {
        if ws.count == 1 { return detail(ws[0]) }
        let n = Set(ws.flatMap { $0.sortedEntries.map(\.exercise) }).count
        let minutes = ws.reduce(0.0) { $0 + ($1.isQuickLog ? 0 : $1.duration) } / 60
        var s = "\(store.day(ws[0].start)) · \(n) exercise\(n > 1 ? "s" : "")"
        if minutes >= 2 { s += " · \(Int(minutes.rounded())) min" }
        return s
    }

    private func weeks(_ ws: [Workout]) -> [Week] {
        var cal = Calendar.current; cal.firstWeekday = 2
        func monday(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d }
        let this = monday(.now)
        var out: [Week] = []
        for w in ws {
            let m = monday(w.start)
            let label = m == this ? "This week" : (cal.date(byAdding: .day, value: 7, to: m) == this ? "Last week" : "Week of " + m.formatted(.dateTime.month(.abbreviated).day()))
            if out.last?.label == label { out[out.count - 1].items.append(w) } else { out.append(Week(label: label, monday: m, items: [w])) }
        }
        return out
    }
}

struct WorkoutDetailView: View {
    @Environment(LiftStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// The press-and-hold Delete asks first: there's no Undo on this page.
    @State private var deletingSet: SetEntry?
    let workout: Workout
    @State private var editing: SetEntry?
    @State private var newSet: SetEntry?
    @State private var deletingExercise: String?
    @State private var confirmDelete = false

    var body: some View {
        let _ = store.revision
        // After "Delete workout" this view can redraw once more while popping; don't touch a deleted model.
        if workout.isDeleted || workout.modelContext == nil {
            Color.clear
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        let es = workout.sortedEntries
        List {
            Section {
                Text(workout.start.formatted(date: .complete, time: .shortened) + (workout.end != nil ? " · " + workout.minutesText : ""))
                    .font(.subheadline).foregroundStyle(.secondary)
                // Not while another workout is under way: that would merge a separate session into this one.
                if store.canResume(workout), (store.active?.entries ?? []).isEmpty {
                    Button { if store.resume(workout) { dismiss() } } label: {
                        Label("Continue this workout", systemImage: "arrow.uturn.backward")
                    }
                    .fontWeight(.semibold).foregroundStyle(Color.okGreen)
                }
            }
            ForEach(uniqueNames(es), id: \.self) { ex in
                let sets = es.filter { $0.exercise == ex }
                Section {
                    FlowLayout {
                        ForEach(sets) { e in
                            Button { editing = e } label: { SetChip(entry: e) }.buttonStyle(.plain)
                                .contextMenu {
                                    Button("Change set", systemImage: "pencil") { editing = e }
                                    Button("Delete set", systemImage: "trash", role: .destructive) { deletingSet = e }
                                }
                        }
                    }
                    .padding(.vertical, 4)
                    if let last = sets.last {
                        Button { newSet = store.addSet(like: last) } label: { Label("Add a set", systemImage: "plus") }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
                    }
                } header: {
                    // Deleting a whole exercise is rare, so it lives in a menu instead of a red button under every exercise.
                    HStack {
                        Text(ex)
                        Spacer()
                        Menu {
                            Button("Delete \(ex)", systemImage: "trash", role: .destructive) { deletingExercise = ex }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.body).frame(width: 44, height: 32).contentShape(Rectangle())
                        }
                        .accessibilityLabel("More for \(ex)")
                    }
                }
            }
            Section {
                Toggle("Light day", isOn: Binding(get: { workout.isLight }, set: { store.setLight($0, workout: workout) }))
            } footer: { Text("Light days stay in your history but don't change your targets.") }
            Section {
                Button("Delete workout", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(store.title(workout))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { EditSetSheet(entry: $0) }
        .sheet(item: $newSet) { EditSetSheet(entry: $0, isNew: true) }
        .confirmationDialog("Delete this set?", isPresented: Binding(get: { deletingSet != nil }, set: { if !$0 { deletingSet = nil } }),
                            titleVisibility: .visible) {
            Button("Delete set", role: .destructive) {
                if let e = deletingSet { _ = store.deleteSet(e); store.clearUndo() }
                deletingSet = nil
            }
        }
        .confirmationDialog("Delete \(deletingExercise ?? "") and all its sets from this workout?",
                            isPresented: Binding(get: { deletingExercise != nil }, set: { if !$0 { deletingExercise = nil } }),
                            titleVisibility: .visible) {
            Button("Delete exercise", role: .destructive) {
                if let ex = deletingExercise { _ = store.deleteExercise(ex, in: workout); store.clearUndo() }
                deletingExercise = nil
            }
        }
        .confirmationDialog("Delete this workout and all its sets?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) { store.deleteWorkout(workout); dismiss() }
        }
    }
}

struct SummaryView: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) private var requestReview
    @AppStorage("beatWorkouts") private var beatWorkouts = 0
    @State private var showPaywall = false   // shown from inside this sheet
    @State private var cheer = false
    @AppStorage("weekGoal") private var goal = 3
    @AppStorage("progressPage2") private var page: ProgressHub.Page = .dashboard
    @State private var unlockedNow: [Milestone] = []
    let workout: Workout

    var body: some View {
        let es = workout.sortedEntries
        let names = uniqueNames(es)
        let ups: [(String, String)] = names.compactMap { ex in
            guard let p = store.lastSession(ex, skip: workout, regularOnly: true) else { return nil }
            let c = Progress.compare(es.filter { $0.exercise == ex }, p.entries)
            return c.hasPrefix("+") ? (ex, c) : nil
        }
        let comparable = names.filter { store.lastSession($0, skip: workout, regularOnly: true) != nil }.count
        let head = workout.isLight ? "Light day logged. Targets stay the same."
            : comparable == 0 ? "First time logging these. Next time, beat them."
            : ups.isEmpty ? "Same as last time. Next time, beat the targets."
            : "You beat last time on \(ups.count) of \(comparable) exercise\(comparable == 1 ? "" : "s") 💪"
        let newBests = store.bests().filter { $0.date >= workout.start }.count
        let finished = store.finishedWorkouts.count
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(head).font(.title2.weight(.bold))
                        if newBests > 0 { Text("🏆 \(newBests) new best\(newBests == 1 ? "" : "s")").font(.headline).foregroundStyle(Color.okGreen) }
                        // Tapped Finish by accident? Pick it straight back up.
                        if store.canResume(workout) {
                            Button { store.resume(workout); dismiss() } label: {
                                Label("Not done? Keep going", systemImage: "arrow.uturn.backward")
                            }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
                            .buttonStyle(.plain).padding(.top, 6)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                // First trend, first best, first streak: shown once each, with a link to see it.
                if !unlockedNow.isEmpty {
                    Section("Unlocked") {
                        ForEach(unlockedNow) { m in
                            Button { dismiss(); page = m.page; store.selectedTab = 2 } label: {
                                HStack(spacing: 12) {
                                    Text(m.icon).font(.title)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.title).font(.headline).foregroundStyle(.primary)
                                        Text(m.text).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    Text("See it ›").fontWeight(.semibold).foregroundStyle(Color.okGreen)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                Section {
                    HStack {
                        stat("Time", workout.isQuickLog ? "–" : workout.minutesText)
                        stat("Exercises", "\(names.count)")
                        stat("Work sets", "\(Progress.expand(es.filter { !$0.isWarmup && !$0.isCardio }).count)")
                    }
                }
                if comparable > 0 || workout.isLight {
                Section(workout.isLight ? "Light day, so targets stay the same" : "Up from last time") {
                    if workout.isLight { Text("Logged as a light day.").foregroundStyle(.secondary) }
                    else if ups.isEmpty { Text("Same as last time. Next time, aim for the targets.").foregroundStyle(.secondary) }
                    else { ForEach(ups, id: \.0) { u in HStack { Text(u.0); Spacer(); Text("▲ \(u.1)").foregroundStyle(Color.okGreen).fontWeight(.semibold) } } }
                }
                }
                // Right after a win, and only once the free trial is over: offer Pro (never during the trial).
                if !ups.isEmpty, !pro.unlocked(finishedWorkouts: finished) {
                    Section {
                        Button { showPaywall = true } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Keep GymTalk Pro").font(.headline).foregroundStyle(.primary)
                                Text("Ask anything about your training, see your report and lift charts, and log hands-free with Siri. \(pro.priceLine).")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    Button { dismiss(); page = .dashboard; store.selectedTab = 2 } label: {
                        HStack {
                            Text("\(store.stats(from: LiftStore.weekStart(.now)).workouts) of \(goal) training days this week").foregroundStyle(.primary)
                            Spacer()
                            Text("See progress ›").fontWeight(.semibold).foregroundStyle(Color.okGreen)
                        }
                    }
                }
            }
            .navigationTitle("Nice work")
            .sheet(isPresented: $showPaywall) { PaywallView().environment(pro) }
            .toolbar { Button("Done") { dismiss() }.fontWeight(.semibold) }
        }
        .sensoryFeedback(.success, trigger: cheer)
        .onAppear {
            cheer = true
            if unlockedNow.isEmpty { unlockedNow = Milestones.claim(for: workout, store: store, goal: goal, trendUnlocked: pro.unlocked(finishedWorkouts: store.finishedWorkouts.count)) }
            // Ask for an App Store rating once, after the 3rd workout where you beat last time.
            if !ups.isEmpty {
                beatWorkouts += 1
                if beatWorkouts == 3 { requestReview() }
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading) { Text(label).font(.caption).foregroundStyle(.secondary); Text(value).font(.title2.weight(.semibold)) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A day with more than one workout (say, a bike ride and a lifting session): one link per session.
struct DayDetailView: View {
    @Environment(LiftStore.self) private var store
    let workouts: [Workout]
    var body: some View {
        let _ = store.revision
        List {
            ForEach(workouts.reversed()) { w in
                if !w.isDeleted, w.modelContext != nil {
                    NavigationLink { WorkoutDetailView(workout: w) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.title(w)).font(.headline)
                            Text(w.start.formatted(date: .omitted, time: .shortened) + (w.sortedEntries.first.map { " · " + LiftStore.text($0) } ?? "") + (w.sortedEntries.count > 1 ? " and more" : ""))
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle(workouts.first.map { store.day($0.start) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
    }
}
