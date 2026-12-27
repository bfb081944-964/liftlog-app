import Charts
import SwiftData
import SwiftUI

/// The Progress tab: Overview (this week, streak, report) · Exercises (lifts and cardio), picked with one segmented control at the top.
struct ProgressHub: View {
    enum Page: String, CaseIterable, Identifiable {
        case dashboard = "Overview", lifts = "Lifts"   // raw values are saved settings: keep them
        var id: String { rawValue }
        /// What the tab says: "Exercises", because it lists cardio too, not only lifts.
        var title: String { self == .dashboard ? "Overview" : "Exercises" }
    }
    @AppStorage("progressPage2") private var page: Page = .dashboard

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $page) { ForEach(Page.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8)
            switch page {
            case .dashboard: OverviewView()
            case .lifts: LiftsView()
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Progress")
        .settingsButton()
    }
}

struct CardBox<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View { Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8) }
}

struct Tile: View {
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

struct GoalRing: View {
    let value: Int; let goal: Int
    var body: some View {
        ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: 10)
            Circle().trim(from: 0, to: min(1, CGFloat(value) / CGFloat(max(goal, 1))))
                .stroke(Color.green, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(value)/\(goal)").font(.title3.weight(.bold)).monospacedDigit()
        }
        .frame(width: 80, height: 80)
        .accessibilityElement().accessibilityLabel("\(value) of \(goal) training days this week")
    }
}

private struct BestList: View {
    @Environment(LiftStore.self) private var store
    let bests: [LiftStore.Best]
    var period = ""   // "7 days" etc. when the list is for a range
    var body: some View {
        let all = store.bests()
        if bests.isEmpty, let last = all.first {
            // They have bests, just none in this range: say so, never show example numbers.
            CardBox {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No new bests in the last \(period).").font(.subheadline)
                    Text("Your latest: \(last.exercise) \(last.text), \(store.day(last.date)).").font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if bests.isEmpty {
            SamplePreview(caption: "Lift heavier or do more reps and your bests show here") { SampleBests() }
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
                // Day 1: show what's coming instead of a blank page.
                VStack(alignment: .leading, spacing: 12) {
                    Text("Here's what you'll see as you log. These are examples; yours fill in after your first workouts.")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 4)
                    DashboardSection()
                    TrendCard()
                    SectionLabel(text: "New bests")
                    SamplePreview(caption: "Lift heavier or do more reps and your bests show here") { SampleBests() }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    DashboardSection()
                    WeekMusclesCard()
                    TrendCard()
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
                    Text(plural(wk.workouts, "training day") + " of \(goal)").font(.subheadline)
                    Text(left > 0 ? "\(left) more to hit your goal" : "Goal hit 💪")
                        .font(.caption.weight(left > 0 ? .regular : .semibold)).foregroundStyle(left > 0 ? Color.secondary : Color.okGreen)
                    if wk.cardioSessions > 0 {
                        Text("Cardio: " + Progress.cardioText(wk.cardio, words: false, withPace: false)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        HStack(alignment: .top, spacing: 12) {
            if st > 0 { Tile(value: plural(st, "week") + " 🔥", label: "in a row at your goal") }
            else if !store.finishedWorkouts.isEmpty { Tile(value: "0 weeks", label: "Train \(goal) days this week to start a streak") }
            else { SamplePreview(caption: "Hit your goal this week to start") { Tile(value: "3 weeks 🔥", label: "streak") } }
            if m30.beat.n > 0 {
                Tile(value: "\(Int((100 * Double(m30.beat.b) / Double(m30.beat.n)).rounded()))%",
                     label: "beat last time · \(m30.beat.b) of \(m30.beat.n) exercises, last 30 days")
            } else { SamplePreview(caption: "After you repeat an exercise") { Tile(value: "80%", label: "beat last time") } }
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
        // "7 days" = today and the 6 days before it, so the dates shown span exactly 7 days.
        let from = Calendar.current.date(byAdding: .day, value: -(days - 1), to: Calendar.current.startOfDay(for: .now)) ?? .now
        let bests = store.bests().filter { $0.date >= from }
        let unlocked = pro.unlocked(finishedWorkouts: store.finishedWorkouts.count)
        let s = store.stats(from: from)
        HStack {
            SectionLabel(text: "Report")
            Spacer()
            // Shares the whole report below (numbers, where your sets went, new bests), so it sits on the heading.
            if unlocked && s.workouts > 0 {
                ShareLink(item: shareText(s, bests)) {
                    Image(systemName: "square.and.arrow.up").font(.body.weight(.semibold)).foregroundStyle(Color.okGreen)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Share this report")
            }
        }
        if unlocked {
            Picker("Range", selection: $days) { Text("7 days").tag(7); Text("30 days").tag(30); Text("Year").tag(365) }
                .pickerStyle(.segmented)
        }
        if !unlocked {
            CardBox { ProTeaser(text: "Your report: training days, sets, training time, where your sets went and new bests.") }
        } else {
            let p = store.stats(from: from.addingTimeInterval(-Double(days) * 86400), to: from)
            Text(days == 365 ? from.formatted(.dateTime.month(.abbreviated).day().year()) + " – " + Date.now.formatted(.dateTime.month(.abbreviated).day().year())
                             : from.formatted(.dateTime.month(.abbreviated).day()) + " – " + Date.now.formatted(.dateTime.month(.abbreviated).day()))
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            if s.workouts == 0 {
                CardBox { Text("No workouts in the last \(label).").foregroundStyle(.secondary) }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    Tile(value: "\(s.workouts)", label: s.workouts == 1 ? "training day" : "training days")
                    Tile(value: "\(s.sets)", label: "work sets")
                    Tile(value: LiftStore.hm(s.time), label: "training time")
                }
                let d = s.workouts - p.workouts
                VStack(alignment: .leading, spacing: 2) {
                    if days > 7 { Text("About " + fmt((Double(s.workouts) / (Double(days) / 7) * 10).rounded() / 10) + " training days a week.").foregroundStyle(.secondary) }
                    if p.workouts > 0 || d != 0 {
                        Text(Self.changeText(d, before: p.workouts, label: label))
                            .fontWeight(d > 0 ? .semibold : .regular).foregroundStyle(d > 0 ? Color.okGreen : Color.secondary)
                    }
                }
                .font(.caption).padding(.horizontal, 4)
                // "Beat last time" is the tile at the top of Overview; not repeated here.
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
            }
        }
        SectionLabel(text: unlocked ? "New bests · last \(label)" : "Your latest bests")
        BestList(bests: Array((unlocked ? bests : store.bests()).prefix(unlocked ? 10 : 3)), period: label)
    }

    static func changeText(_ d: Int, before: Int, label: String) -> String {
        if d > 0 { return "▲ " + plural(d, "more training day") + " than the " + label + " before (\(before))" }
        if d < 0 { return plural(-d, "fewer training day") + " than the " + label + " before (\(before))" }
        return "Same number of training days as the " + label + " before"
    }

    private func shareText(_ s: LiftStore.Stats, _ bests: [LiftStore.Best]) -> String {
        var o = ["GymTalk, last \(label):", plural(s.workouts, "training day") + ", \(s.sets) work sets, " + LiftStore.hm(s.time) + " training time."]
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
                    Text("\(n) of \(goal) training days this week").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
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

/// During a workout: "Beat last time on 2 of 5 exercises so far", with a bar.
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
                    (Text("Beat last time on ") + Text("\(o.b) of \(o.n)").bold().foregroundColor(Color.okGreen) + Text(" exercises so far"))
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


// MARK: - Previews of what's coming (so a new user's Progress page never looks empty)

/// Shows an example faded behind a short label, e.g. "After you repeat an exercise".
struct SamplePreview<C: View>: View {
    let caption: String
    @ViewBuilder var content: C
    var body: some View {
        content
            .opacity(0.35)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay(alignment: .bottom) {
                Label(caption, systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(Color.okGreen)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
                    .accessibilityLabel("Coming soon: " + caption)
            }
    }
}

/// An example line chart (a bench press going up), used before someone has their own.
struct SampleTrendChart: View {
    var title = "Bench press"
    var plain = false   // no lift name or ▲ figure: used on an exercise page, where those would look like the user's own numbers
    @AppStorage("unit") private var unitRaw = "lb"
    private var kg: Bool { unitRaw == "kg" }
    private var pts: [Double] { kg ? [60, 60, 62.5, 62.5, 65, 67.5] : [135, 135, 140, 140, 145, 150] }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !plain {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text(kg ? "▲ +7.5 kg" : "▲ +15 lb").font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
                }
            }
            Chart(Array(pts.enumerated()), id: \.offset) { i, v in
                LineMark(x: .value("Week", i), y: .value("Weight", v)).foregroundStyle(Color.okGreen).interpolationMethod(.catmullRom)
                PointMark(x: .value("Week", i), y: .value("Weight", v)).foregroundStyle(Color.okGreen)
            }
            .chartYScale(domain: kg ? 55...70 : 125...155).chartXAxis(.hidden)
            .frame(height: 120)
        }
    }
}

struct SampleBests: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array([("Bench press", "150 lb × 6"), ("Squat", "205 lb × 5"), ("Lat pulldown", "120 lb × 10")].enumerated()), id: \.offset) { i, r in
                HStack { Text(r.0).font(.headline); Spacer(); Text(r.1).fontWeight(.semibold).monospacedDigit() }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                if i < 2 { Divider().padding(.leading, 16) }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// On Overview: one lift as a small chart. By default the lift with the most sessions; tap its name to pick another.
struct TrendCard: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @AppStorage("trendLift") private var chosen = ""
    var body: some View {
        let _ = store.revision
        let options = charted()
        let pick = options.first { $0.name == chosen } ?? topLift(options)
        SectionLabel(text: "Trend")
        if let pick {
            let ex = pick.name
            let reg = pick.sessions
            let auto = pick.name != chosen
            if pro.unlocked(finishedWorkouts: store.finishedWorkouts.count) {
                let unit = Progress.unit(reg.last!.entries)
                let vals = reg.suffix(12).map { LiftDetailView.metric($0.entries, cardio: false, unit: unit) }
                let change = (vals.last ?? 0) - (vals.first ?? 0)
                CardBox {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            // The lift name is a menu: pick which lift this chart follows.
                            Menu {
                                Button { chosen = "" } label: { if auto { Label("Most-logged lift", systemImage: "checkmark") } else { Text("Most-logged lift") } }
                                Divider()
                                ForEach(options.map(\.name).sorted(), id: \.self) { n in
                                    Button { chosen = n } label: { if !auto && n == ex { Label(n, systemImage: "checkmark") } else { Text(n) } }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(ex).font(.headline).foregroundStyle(.primary).lineLimit(1)
                                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel("Trend for \(ex). Change lift")
                            Spacer()
                            if change > 0 { Text("▲ +" + fmt(change) + " " + unit.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen) }
                        }
                        NavigationLink { LiftDetailView(exercise: ex) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Chart(Array(vals.enumerated()), id: \.offset) { i, v in
                                    LineMark(x: .value("Session", i), y: .value("Top set", v)).foregroundStyle(Color.okGreen)
                                    PointMark(x: .value("Session", i), y: .value("Top set", v)).foregroundStyle(Color.okGreen)
                                }
                                .chartYScale(domain: .automatic(includesZero: false)).chartXAxis(.hidden)
                                .frame(height: 120)
                                HStack {
                                    Text(caption(auto: auto, unit: unit, sessions: Array(reg.suffix(12))))
                                        .font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                CardBox { ProTeaser(text: "See your \(ex) trend chart.") }
            }
        } else {
            SamplePreview(caption: "Log the same lift in 2 workouts to see your first trend") { CardBox { SampleTrendChart() } }
        }
    }

    /// "Your most-logged lift · heaviest work set (lb) · last 3 sessions · Dec 14 – Dec 22". Built here: inline it's too slow for the compiler.
    private func caption(auto: Bool, unit: WeightUnit, sessions: [LiftStore.Session]) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        let first: String = sessions.first?.date.formatted(style) ?? ""
        let last: String = sessions.last?.date.formatted(style) ?? ""
        let lead: String = auto ? "Your most-logged lift · " : ""
        let mid: String = "heaviest work set (" + unit.rawValue + ") · last \(sessions.count) sessions · "
        return lead + mid + first + " – " + last
    }

    /// Weights lifts with at least 2 regular sessions and a weight to chart.
    private func charted() -> [(name: String, sessions: [LiftStore.Session])] {
        store.knownNames.compactMap { ex in
            let reg: [LiftStore.Session] = store.sessions(ex).filter { !$0.isLight }
            guard reg.count > 1, let last = reg.last, !Progress.isCardio(last.entries),
                  LiftDetailView.metric(last.entries, cardio: false) > 0 else { return nil }   // skip bodyweight-only lifts (a flat line at 0)
            return (ex, reg)
        }
    }

    /// The lift with the most regular sessions (newest wins a tie).
    private func topLift(_ options: [(name: String, sessions: [LiftStore.Session])]) -> (name: String, sessions: [LiftStore.Session])? {
        var best: (name: String, sessions: [LiftStore.Session])? = nil
        for o in options {
            if let b = best {
                let newer = (o.sessions.last?.date ?? .distantPast) > (b.sessions.last?.date ?? .distantPast)
                if o.sessions.count > b.sessions.count || (o.sessions.count == b.sessions.count && newer) { best = o }
            } else {
                best = o
            }
        }
        return best
    }
}
