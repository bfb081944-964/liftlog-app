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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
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
                Text(g.done ? (g.last.map { $0.formatted(.dateTime.weekday(.abbreviated)) } ?? "") + " · \(g.sets) set\(g.sets == 1 ? "" : "s")" : "Not yet")
                    .font(.caption).foregroundStyle(.secondary)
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

    var body: some View {
        let mine = Set(store.knownNames)
        let list = store.suggestions(for: group, limit: 20)
        List {
            Section {
                ForEach(list, id: \.self) { n in
                    HStack {
                        Text(n)
                        Spacer()
                        if mine.contains(n) { Text("You've done this").font(.caption).foregroundStyle(.secondary) }
                    }
                }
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

