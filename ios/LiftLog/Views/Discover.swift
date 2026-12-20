import SwiftUI

// MARK: - Welcome: three short screens on first open (new users only, skippable)

struct WelcomeView: View {
    let done: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { done() }.foregroundStyle(.secondary).padding()
            }
            TabView(selection: $page) {
                card(icon: "mic.circle.fill",
                     title: "Say your sets",
                     text: "Tap the mic and talk: “bench press, 135 for 10.” GymTalk writes it down. No typing, no notebook.") {
                    example("Bench press", "135 lb × 10", note: "✓ Saved")
                }
                .tag(0)
                card(icon: "arrow.up.right.circle.fill",
                     title: "Beat last time",
                     text: "GymTalk remembers every lift and shows you what to beat today. Add a rep or a little weight each time.") {
                    example("Bench press", "Last time 135 lb × 10", note: "Today: try 135 × 11")
                }
                .tag(1)
                card(icon: "chart.line.uptrend.xyaxis.circle.fill",
                     title: "Watch yourself get stronger",
                     text: "Trends, streaks, new bests and weekly reports fill in as you train. You'll see your first trend after your 2nd workout.") {
                    SampleTrendChart()
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < 2 { withAnimation { page += 1 } } else { done() }
            } label: {
                Text(page < 2 ? "Next" : "Start logging").fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 52)
            }
            .buttonStyle(.borderedProminent).tint(.green)
            .padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 8)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func card<C: View>(icon: String, title: String, text: String, @ViewBuilder extra: () -> C) -> some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            Image(systemName: icon).font(.system(size: 64)).foregroundStyle(Color.okGreen)
            Text(title).font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
            Text(text).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            extra().padding(.top, 6)
            Spacer(minLength: 40)
        }
        .padding(.horizontal, 28)
    }

    private func example(_ name: String, _ line: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.headline)
            Text(line).foregroundStyle(.secondary)
            Text(note).fontWeight(.semibold).foregroundStyle(Color.okGreen)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - "Unlocked" moments, shown once each on the workout summary

enum Milestone: String, CaseIterable, Identifiable {
    case trend, best, streak
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .trend: "📈"
        case .best: "🏆"
        case .streak: "🔥"
        }
    }
    var title: String {
        switch self {
        case .trend: "Your first trend is ready"
        case .best: "Your first new best"
        case .streak: "Streak started"
        }
    }
    var text: String {
        switch self {
        case .trend: "Now you can see how your lifts change over time."
        case .best: "Your bests list is up and running. Keep beating it."
        case .streak: "You hit your weekly goal. Hit it next week to keep it going."
        }
    }
    var page: ProgressHub.Page { self == .trend ? .lifts : .dashboard }
}

@MainActor
enum Milestones {
    private static var key: String {
        UserDefaults.standard.bool(forKey: "previewNewUser") ? "milestonesShown.preview" : "milestonesShown"
    }
    static func resetPreview() { UserDefaults.standard.removeObject(forKey: "milestonesShown.preview") }
    private static var shown: Set<String> {
        get { Set((UserDefaults.standard.string(forKey: key) ?? "").split(separator: ",").map(String.init)) }
        set { UserDefaults.standard.set(newValue.sorted().joined(separator: ","), forKey: key) }
    }

    /// People who already have a few workouts don't get "first" messages for things they've seen.
    static func prime(_ store: LiftStore) {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "milestonesPrimed"), !d.bool(forKey: "previewNewUser") else { return }
        d.set(true, forKey: "milestonesPrimed")
        if store.finishedWorkouts.count >= 2 { shown = Set(Milestone.allCases.map(\.rawValue)) }
    }

    /// Milestones this workout reached for the first time. Marks them as shown and flags the Progress tab.
    static func claim(for w: Workout, store: LiftStore, goal: Int) -> [Milestone] {
        guard !w.isLight else { return [] }
        var seen = shown
        var out: [Milestone] = []
        func reached(_ m: Milestone) -> Bool {
            switch m {
            case .trend: return store.beat(w).n > 0
            case .best: return store.bests().contains { $0.date >= w.start }
            case .streak: return store.streak(goal: goal) >= 1
            }
        }
        for m in Milestone.allCases where !seen.contains(m.rawValue) && reached(m) {
            out.append(m); seen.insert(m.rawValue)
        }
        if !out.isEmpty {
            shown = seen
            UserDefaults.standard.set(true, forKey: "progressNew")
        }
        return out
    }
}
