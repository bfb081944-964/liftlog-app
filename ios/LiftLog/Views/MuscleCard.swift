import SwiftUI
import SwiftData

/// "This week": one chip per muscle group, green when trained, grey when not yet.
/// Tap a chip for exercises for that group, to plan what to do next.
struct WeekMusclesCard: View {
    @Environment(LiftStore.self) private var store
    @Query private var entries: [SetEntry]
    @State private var picked: MuscleGroup?

    var body: some View {
        let _ = store.revision
        let _ = entries.count
        let c = store.coverage()
        let missing = c.filter { !$0.done }.count
        SectionLabel(text: "Muscles this week")
        CardBox {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(c) { g in
                        Button { picked = g.group } label: { chip(g) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(g.group.title + (g.done ? ", trained, \(g.sets) sets" : ", not trained yet"))
                            .accessibilityHint("Shows exercises for \(g.group.title.lowercased())")
                    }
                }
                Text(missing == 0 ? "Every group trained this week. Nice work."
                     : "Tap a group to see exercises for it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .sheet(item: $picked) { g in
            NavigationStack { GroupExercisesView(group: g) }.presentationDetents([.medium, .large])
        }
    }

    private func chip(_ g: LiftStore.GroupCoverage) -> some View {
        HStack(spacing: 6) {
            Image(systemName: g.done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(g.done ? Color.okGreen : Color.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(g.group.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(g.done ? (g.last.map { $0.formatted(.dateTime.weekday(.abbreviated)) } ?? "") + " · \(g.sets) set\(g.sets == 1 ? "" : "s")" : "Not yet")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(minHeight: 48)
        .background((g.done ? Color.okGreen.opacity(0.12) : Color(.tertiarySystemFill)), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// Exercises for one muscle group: the person's own first, then standard ones.
struct GroupExercisesView: View {
    @Environment(LiftStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let group: MuscleGroup

    /// "Last: Mon" for an exercise the person has logged.
    private func lastDone(_ n: String) -> String {
        guard let d = store.allEntries().filter({ $0.exercise == n }).compactMap({ $0.workout?.start }).max() else { return "" }
        return "Last: " + d.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        let mine = Set(store.knownNames)
        let list = store.suggestions(for: group, limit: 20)
        List {
            Section {
                ForEach(list, id: \.self) { n in
                    if mine.contains(n) {
                        // One you've done: open its history, the same page as on the Exercises tab.
                        NavigationLink { LiftDetailView(exercise: n) } label: {
                            HStack {
                                Text(n)
                                Spacer()
                                Text(lastDone(n)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(n)
                    }
                }
            } header: {
                Text(mine.isEmpty ? "Ideas to try" : "Tap one you've done to see your history. The rest are ideas to try.")
            } footer: {
                Text(group == .cardio ? "To log it, say something like “treadmill, 20 minutes”."
                     : "To log one, say something like “\(list.first ?? "bench press"), 10 reps at 100”.")
            }
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}


extension View {
    /// The Settings gear, top right, on every tab.
    func settingsButton() -> some View { modifier(SettingsButton()) }
}

private struct SettingsButton: ViewModifier {
    @State private var show = false
    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { show = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $show) { SettingsView() }
    }
}
