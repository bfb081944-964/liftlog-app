import SwiftData
import SwiftUI

/// The Progress tab: Overview (this week, streak, report) · Lifts, picked with one segmented control at the top.
struct ProgressHub: View {
    enum Page: String, CaseIterable, Identifiable { case dashboard = "Overview", lifts = "Lifts"; var id: String { rawValue } }
    @AppStorage("progressPage2") private var page: Page = .dashboard

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $page) { ForEach(Page.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8)
            switch page {
            case .dashboard: OverviewView()
            case .lifts: LiftsView()
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Progress")
    }
}

private struct CardBox<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct SectionLabel: View {
    let text: String
    var body: some View { Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8) }
}

private struct Tile: View {
    let value: String; let label: String
    var body: some View {
        CardBox {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct GoalRing: View {
    let value: Int; let goal: Int
    var body: some View {
        ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: 10)
            Circle().trim(from: 0, to: min(1, CGFloat(value) / CGFloat(max(goal, 1))))
                .stroke(Color.green, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(value)/\(goal)").font(.title3.weight(.bold)).monospacedDigit()
        }
        .frame(width: 80, height: 80)
        .accessibilityElement().accessibilityLabel("\(value) of \(goal) workouts this week")
    }
}

private struct BestList: View {
    @Environment(LiftStore.self) private var store
    let bests: [LiftStore.Best]
    var body: some View {
        if bests.isEmpty {
            CardBox { Text("Lift heavier, or do more reps at the same weight, and your new bests show here.").font(.subheadline).foregroundStyle(.secondary) }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(bests.enumerated()), id: \.element.id) { i, b in
                    NavigationLink { LiftDetailView(exercise: b.exercise) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.exercise).font(.headline).foregroundStyle(.primary).lineLimit(1)
                                Text(store.day(b.date)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 12)
                            Text(b.text).fontWeight(.semibold).monospacedDigit().foregroundStyle(.primary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < bests.count - 1 { Divider().padding(.leading, 16) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

private func plural(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }

/// One screen: this week and streak on top, the report below (Pro), new bests at the end.
struct OverviewView: View {
    @Environment(LiftStore.self) private var store
    @Query private var entries: [SetEntry]
    var body: some View {
        let _ = store.revision
        let _ = entries.count
        ScrollView {
            if store.loggedWorkouts().isEmpty {
                ContentUnavailableView("No workouts yet", systemImage: "chart.bar", description: Text("Log your first workout and your progress shows here."))
                    .padding(.top, 40)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    DashboardSection()
                    ReportSection()
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
    }
}

struct DashboardSection: View {
    @Environment(LiftStore.self) private var store
    @Query private var entries: [SetEntry]
    @AppStorage("weekGoal") private var goal = 3

    var body: some View {
        let _ = store.revision
        let wk = store.stats(from: LiftStore.weekStart(.now))
        let m30 = store.stats(from: .now.addingTimeInterval(-30 * 86400))
        let st = store.streak(goal: goal)
        let left = max(0, goal - wk.workouts)
        CardBox {
            HStack(spacing: 16) {
                GoalRing(value: wk.workouts, goal: goal)
                VStack(alignment: .leading, spacing: 3) {
                    Text("This week").font(.headline)
                    Text(plural(wk.workouts, "workout") + " of \(goal)").font(.subheadline)
                    Text(left > 0 ? "\(left) more to hit your goal" : "Goal hit 💪")
                        .font(.caption.weight(left > 0 ? .regular : .semibold)).foregroundStyle(left > 0 ? Color.secondary : Color.okGreen)
                    if wk.cardioSessions > 0 {
                        Text("Cardio: " + Progress.cardioText(wk.cardio, words: false, withPace: false)).font(.caption).foregroundStyle(.secondary)
                    }
                    Stepper("Weekly goal: \(goal)", value: $goal, in: 1...7).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        HStack(alignment: .top, spacing: 12) {
            if st > 0 { Tile(value: plural(st, "week") + " 🔥", label: "in a row at your goal") }
            else { Tile(value: "Streak", label: "Hit your weekly goal to start one") }
            if m30.beat.n > 0 {
                Tile(value: "\(Int((100 * Double(m30.beat.b) / Double(m30.beat.n)).rounded()))%",
                     label: "of exercises beat last time (\(m30.beat.b) of \(m30.beat.n), last 30 days)")
            } else { Tile(value: "–", label: "Shows once you repeat an exercise") }
        }
    }
}

struct ReportSection: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Query private var entries: [SetEntry]
    @AppStorage("reportDays") private var days = 7

    private var label: String { days == 7 ? "7 days" : days == 30 ? "30 days" : "year" }

    var body: some View {
        let _ = store.revision
        let from = Date.now.addingTimeInterval(-Double(days) * 86400)
        let bests = store.bests().filter { $0.date >= from }
        let unlocked = pro.unlocked(finishedWorkouts: store.finishedWorkouts.count)
        SectionLabel(text: "Report")
        Picker("Range", selection: $days) { Text("7 days").tag(7); Text("30 days").tag(30); Text("Year").tag(365) }
            .pickerStyle(.segmented)
        if !unlocked {
            CardBox { ProTeaser(text: "Your report: workouts, sets, time, where your sets went, and how often you beat last time.") }
        } else {
            let s = store.stats(from: from)
            let p = store.stats(from: from.addingTimeInterval(-Double(days) * 86400), to: from)
            Text(days == 365 ? from.formatted(.dateTime.month(.abbreviated).day().year()) + " – " + Date.now.formatted(.dateTime.month(.abbreviated).day().year())
                             : from.formatted(.dateTime.month(.abbreviated).day()) + " – " + Date.now.formatted(.dateTime.month(.abbreviated).day()))
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            if s.workouts == 0 {
                CardBox { Text("No workouts in the last \(label).").foregroundStyle(.secondary) }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    Tile(value: "\(s.workouts)", label: s.workouts == 1 ? "workout" : "workouts")
                    Tile(value: "\(s.sets)", label: "work sets")
                    Tile(value: LiftStore.hm(s.time), label: "in the gym")
                }
                let d = s.workouts - p.workouts
                VStack(alignment: .leading, spacing: 2) {
                    if days > 7 { Text("About " + fmt((Double(s.workouts) / (Double(days) / 7) * 10).rounded() / 10) + " workouts a week.").foregroundStyle(.secondary) }
                    if p.workouts > 0 || d != 0 {
                        Text(d > 0 ? "▲ \(d) vs the \(label) before" : d < 0 ? "▼ \(-d) vs the \(label) before" : "Same as the \(label) before")
                            .fontWeight(d > 0 ? .semibold : .regular).foregroundStyle(d > 0 ? Color.okGreen : Color.secondary)
                    }
                }
                .font(.caption).padding(.horizontal, 4)
                if s.beat.n > 0 {
                    CardBox {
                        VStack(alignment: .leading, spacing: 8) {
                            (Text("Beat last time on ") + Text("\(s.beat.b) of \(s.beat.n)").bold() + Text(" exercises (\(Int((100 * Double(s.beat.b) / Double(s.beat.n)).rounded()))%)")).font(.subheadline)
                            ProgressView(value: Double(s.beat.b), total: Double(s.beat.n)).tint(.green)
                        }
                    }
                }
                if !s.groups.isEmpty {
                    SectionLabel(text: "Where your sets went")
                    CardBox {
                        VStack(spacing: 10) {
                            ForEach(s.groups) { gc in
                                HStack(spacing: 10) {
                                    Text(gc.group.title).font(.subheadline).frame(width: 82, alignment: .leading)
                                    ProgressView(value: Double(gc.sets), total: Double(s.groups.first?.sets ?? 1)).tint(.green)
                                    Text(plural(gc.sets, "set") + " · \(Int((100 * Double(gc.sets) / Double(max(s.sets, 1))).rounded()))%")
                                        .font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
                if s.cardioSessions > 0 {
                    SectionLabel(text: "Cardio")
                    CardBox { Text(plural(s.cardioSessions, "session") + " · " + Progress.cardioText(s.cardio, words: false)).font(.subheadline) }
                }
                ShareLink(item: shareText(s, bests)) {
                    Label("Share this report", systemImage: "square.and.arrow.up").fontWeight(.semibold)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        SectionLabel(text: "New bests")
        BestList(bests: Array((unlocked ? bests : store.bests()).prefix(unlocked ? 10 : 3)))
    }

    private func shareText(_ s: LiftStore.Stats, _ bests: [LiftStore.Best]) -> String {
        var o = ["Lift Log, last \(label):", plural(s.workouts, "workout") + ", \(s.sets) work sets, " + LiftStore.hm(s.time) + " in the gym."]
        if s.beat.n > 0 { o.append("Beat last time on \(s.beat.b) of \(s.beat.n) exercises.") }
        if s.cardioSessions > 0 { o.append("Cardio: " + Progress.cardioText(s.cardio, words: false) + ".") }
        if !bests.isEmpty { o.append("New bests: " + bests.prefix(5).map { "\($0.exercise) \($0.text)" }.joined(separator: ", ") + ".") }
        return o.joined(separator: "\n")
    }
}

/// On the Workout page between workouts: a small "This week" card that opens the Dashboard.
struct WeekGlance: View {
    @Environment(LiftStore.self) private var store
    @AppStorage("weekGoal") private var goal = 3
    @AppStorage("progressPage2") private var page: ProgressHub.Page = .dashboard
    var body: some View {
        let _ = store.revision
        let n = store.stats(from: LiftStore.weekStart(.now)).workouts
        let st = store.streak(goal: goal)
        let left = max(0, goal - n)
        let sub = [st > 0 ? "🔥 \(st)-week streak" : nil,
                   left > 0 ? "\(left) more to hit your goal" : (st == 0 ? "Goal hit 💪" : nil)]
            .compactMap { $0 }.joined(separator: " · ")
        Button { page = .dashboard; store.selectedTab = 2 } label: {
            HStack(spacing: 12) {
                GoalRing(value: n, goal: goal).scaleEffect(0.6).frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(n) of \(goal) workouts this week").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(sub).font(.caption).foregroundStyle(left > 0 ? Color.secondary : Color.okGreen)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens your progress")
    }
}

/// During a workout: "Beat last time: 2 of 5 · 3 to go", with a bar.
struct ToGoBar: View {
    @Environment(LiftStore.self) private var store
    let workout: Workout
    var body: some View {
        let _ = store.revision
        let o = store.beat(workout)
        if o.n > 0 {
            VStack(alignment: .leading, spacing: 6) {
                if o.b == o.n {
                    Text("Beat last time on all \(o.n) 💪").fontWeight(.semibold).foregroundStyle(Color.okGreen)
                } else {
                    (Text("Beat last time: ") + Text("\(o.b) of \(o.n)").bold().foregroundColor(Color.okGreen) + Text(" · \(o.n - o.b) to go"))
                }
                ProgressView(value: Double(o.b), total: Double(o.n)).tint(.green)
            }
            .font(.subheadline)
            .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .combine)
        }
    }
}
