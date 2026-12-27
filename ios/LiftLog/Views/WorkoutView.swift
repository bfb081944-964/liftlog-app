import AppIntents
import SwiftData
import SwiftUI

struct MainTabs: View {
    @Environment(LiftStore.self) private var store
    @Environment(Assistant.self) private var assistant
    @AppStorage("progressNew") private var progressNew = false
    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.selectedTab) {
            NavigationStack { WorkoutView().withTalkBar() }
                .tabItem { Label("Workout", systemImage: "dumbbell") }.tag(0)
            NavigationStack { HistoryView().withTalkBar() }
                .tabItem { Label("History", systemImage: "calendar") }.tag(1)
            NavigationStack { ProgressHub().withTalkBar() }
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(2)
                .badge(progressNew ? Text("New") : nil)
        }
        .onChange(of: store.selectedTab) { _, t in
            assistant.dismiss()
            if t == 2 { progressNew = false }
        }
    }
}

struct WorkoutView: View {
    @Environment(LiftStore.self) private var store
    @Environment(ProStore.self) private var pro
    @Environment(Assistant.self) private var assistant
    @Query(sort: \Workout.start) private var workouts: [Workout]
    @State private var editing: SetEntry?
    @State private var deletingExercise: String?
    @AppStorage("editedASet") private var editedASet = false
    @State private var expanded: Set<String> = []
    @State private var collapsed: Set<String> = []   // the newest card starts open; these were closed by tapping
    @State private var showSettings = false
    @State private var showHow = false
    @AppStorage("showSiriTip") private var showSiriTip = true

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
            // Settings is in the same top-right spot on every tab; Finish sits beside it during a workout.
            ToolbarItemGroup(placement: .topBarTrailing) {
                if active != nil { Button("Finish") { store.finish() }.fontWeight(.semibold) }
                Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
            }
        }
        .sheet(item: $editing) { EditSetSheet(entry: $0) }
        .confirmationDialog("Delete \(deletingExercise ?? "") and all its sets from this workout?",
                            isPresented: Binding(get: { deletingExercise != nil }, set: { if !$0 { deletingExercise = nil } }),
                            titleVisibility: .visible) {
            Button("Delete exercise", role: .destructive) {
                if let ex = deletingExercise, let w = store.active {
                    let r = store.deleteExercise(ex, in: w)
                    assistant.show(r.text, ops: r.ops)   // the reply card offers Undo
                }
                deletingExercise = nil
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    @ViewBuilder private func activeView(_ w: Workout) -> some View {
        let es = w.sortedEntries
        let order = uniqueNames(es.reversed())
        HStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(duration(ctx.date.timeIntervalSince(w.start)))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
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
        ToGoBar(workout: w)
        if order.isEmpty {
            Text("Tap the mic and say your first set, like “bench press, 10 reps at 135”.")
                .foregroundStyle(.secondary).padding(20).frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        ForEach(Array(order.enumerated()), id: \.element) { i, ex in
            let today = es.filter { $0.exercise == ex }
            if i == 0 ? !collapsed.contains(ex) : expanded.contains(ex) {
                let focused = store.focus == ex
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        // Tap the name to close the card again.
                        Button {
                            withAnimation { expanded.remove(ex); collapsed.insert(ex); if focused { store.focus = nil } }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(ex).font(.headline).foregroundStyle(.primary)
                                Image(systemName: "chevron.up").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(ex), close")
                        if Assistant.consent == "yes" {
                        Button { store.focus = focused ? nil : ex } label: {
                            Label(focused ? "Say the fix now" : "Fix by voice", systemImage: "mic.fill")
                                .font(.caption.weight(focused ? .semibold : .regular)).foregroundStyle(focused ? Color.okGreen : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Then tap the mic and say the change")
                        }
                        Menu {
                            Button("Delete \(ex)", systemImage: "trash", role: .destructive) { deletingExercise = ex }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.body).foregroundStyle(.secondary)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("More for \(ex)")
                    }
                    BeatLine(exercise: ex, today: today, workout: w)
                    FlowLayout {
                        ForEach(today) { e in
                            Button { editing = e } label: { SetChip(entry: e) }.buttonStyle(.plain)
                                .contextMenu {
                                    Button("Change set", systemImage: "pencil") { editing = e }
                                    Button("Delete set", systemImage: "trash", role: .destructive) {
                                        let r = store.deleteSet(e); assistant.show(r.text, ops: r.ops)
                                    }
                                }
                        }
                    }
                    // Teach it until they've edited a set once, then get out of the way.
                    if !today.isEmpty && !editedASet {
                        Label("Tap a set to change the weight or reps, or delete it", systemImage: "pencil")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
                    }
                    TargetLines(exercise: ex, today: today, workout: w)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                .overlay { if focused { RoundedRectangle(cornerRadius: 16).stroke(Color.green, lineWidth: 2) } }
            } else {
                // Opening a card is just looking: it doesn't change where the next set goes.
                Button { withAnimation { expanded.insert(ex); collapsed.remove(ex) } } label: {
                    HStack {
                        Text(ex).font(.headline).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 12)
                        Text(Progress.compact(today)).foregroundStyle(.secondary).lineLimit(1).fixedSize().layoutPriority(1)
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var idleView: some View {
        let done = store.finishedWorkouts
        // Always say what the app is for (NN/g: lead with what it does).
        Text("Log by voice, your gym notebook. Add a rep or a little weight each time.").font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, -8)
        if !done.isEmpty { WeekGlance() }
        SmartVoiceCard()
        if let last = done.last {
            Text("Last time").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            NavigationLink { WorkoutDetailView(workout: last) } label: { WorkoutCard(workout: last) }.buttonStyle(.plain)
        }
        // Teach the whole loop in place until someone has a few workouts (HIG: teach in context, no intro screens).
        if done.count < 3 || showHow { howItWorks(hasHistory: !done.isEmpty) }
        // Apple's standard Siri tip, until dismissed: "Hey Siri, log a set in GymTalk".
        // Siri logging is a Pro feature after the trial, so don't advertise it to people who can't use it.
        if siriAllowed { SiriTipView(intent: TellLiftLogIntent(), isVisible: $showSiriTip).padding(.top, 4) }
        if done.count >= 3 {
            // Experienced users can still find the steps again.
            Button(showHow ? "Hide what you can say" : "What can I say?") { withAnimation { showHow.toggle() } }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
                .frame(maxWidth: .infinity).padding(.top, 4)
        }
        // No start button: saying the first set starts the workout and its timer.
    }

    private var siriAllowed: Bool { pro.unlocked(finishedWorkouts: store.finishedWorkouts.count) }

    @ViewBuilder private func howItWorks(hasHistory: Bool) -> some View {
        let u = store.unit.rawValue
        let w = u == "kg" ? (hasHistory ? "62.5" : "60") : (hasHistory ? "140" : "135")
        let logEx = "Bench press, 10 reps at \(w) \(u)"
        let cardioEx = "Stationary bike, 50 minutes, 10 km"
        let askEx = "What did I do on bench last time?"
        let coachEx = "How's my bench going?"
        Text("Tap the green mic and say").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 8)
        VStack(alignment: .leading, spacing: 0) {
            // The three things you can do, each with equal weight (lifts, cardio, last time).
            row("dumbbell.fill", "Log a lift", example: logEx) {
                // A demo: show what a saved set looks like without saving a made-up one.
                assistant.show("✓ Bench press: 1 × 10 at \(w) \(u).\nThat's how a set gets saved. This was only an example, so nothing was saved. Tap the mic to log a real one.", heard: logEx)
            }
            Divider().padding(.leading, 56)
            row("figure.indoor.cycle", "Log cardio", example: cardioEx) {
                assistant.show("✓ Stationary bike: 50 min · 10 km (12 km/h).\nThat's how cardio gets saved. This was only an example, so nothing was saved. Tap the mic to log a real one.", heard: cardioEx)
            }
            Divider().padding(.leading, 56)
            row("clock.arrow.circlepath", "Ask about last time", example: askEx) {
                if hasHistory { Task { await assistant.send(askEx) } }
                else { assistant.show("After your first workout, I'll answer this with your sets and weights from last time, so you know what to add next.", heard: askEx) }
            }
            Divider().padding(.leading, 56)
            row("sparkles", "Ask about your training", example: coachEx) {
                if Assistant.consent != "yes" { assistant.offerSmartVoice(hasHistory ? coachEx : "") }
                else if hasHistory { Task { await assistant.send(coachEx) } }
                else { assistant.show("After a couple of workouts, I'll tell you how each lift is trending and what to aim for next.", heard: coachEx) }
            }
            if siriAllowed {
                (Text("Hands busy? ").foregroundStyle(Color.okGreen).fontWeight(.semibold) + Text("Say “Hey Siri, log a set in GymTalk”. It answers out loud.").foregroundStyle(.secondary))
                    .font(.footnote)
                    .padding(.horizontal, 16).padding(.top, 2)
            }
            (Text("Then beat it: ").foregroundStyle(Color.okGreen).fontWeight(.semibold) + Text("add a rep, a little weight, or a bit more distance.").foregroundStyle(.secondary))
                .font(.footnote)
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func row(_ icon: String, _ title: String, example: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(Color.okGreen)
                .frame(width: 28, height: 28).background(Color.green.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Button(action: action) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("“\(example)”").foregroundStyle(.primary).multilineTextAlignment(.leading)
                        Label("Tap to try", systemImage: "hand.tap").font(.caption.weight(.semibold)).foregroundStyle(Color.okGreen)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows what happens. Nothing is saved.")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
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


/// Shown on the Workout page while smart voice is off, so people know the AI coach exists. Can be closed.
struct SmartVoiceCard: View {
    @Environment(Assistant.self) private var assistant
    @AppStorage("hideSmartCard") private var hiddenReal = false
    @AppStorage("hideSmartCard.preview") private var hiddenPreview = false
    @AppStorage("previewNewUser") private var previewing = false
    @AppStorage("aiConsent") private var consentReal = ""          // watched so the card hides the moment it's turned on
    @AppStorage("aiConsent.preview") private var consentPreview = ""
    var body: some View {
        let hidden = previewing ? hiddenPreview : hiddenReal
        let on = (previewing ? consentPreview : consentReal) == "yes"
        if !on && !hidden {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(Color.okGreen)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Smart voice is off").font(.headline)
                    Text("Turn it on to ask questions like “how's my bench going?” and fix sets by voice.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Turn on smart voice") { assistant.offerSmartVoice("") }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen).padding(.top, 2)
                }
                Spacer(minLength: 0)
                Button { withAnimation { if previewing { hiddenPreview = true } else { hiddenReal = true } } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Hide")
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
