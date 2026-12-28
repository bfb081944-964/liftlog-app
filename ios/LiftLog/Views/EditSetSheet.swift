import SwiftData
import SwiftUI

struct EditSetSheet: View {
    @Environment(LiftStore.self) private var store
    @Environment(Assistant.self) private var assistant
    @Environment(\.dismiss) private var dismiss
    let entry: SetEntry
    /// A set just added from History: Cancel removes it again.
    var isNew = false
    @State private var weight: Double = 0
    @State private var reps = 0
    @State private var sets = 1
    @State private var warmup = false
    @State private var startedWarmup: Bool?   // what it was when the sheet opened, so Cancel can put it back
    @State private var minutes: Double = 0
    @State private var distance: Double = 0

    var body: some View {
        // After "Delete set" the sheet can redraw once more while closing; don't touch a deleted model.
        if entry.isDeleted || entry.modelContext == nil {
            Color.clear
        } else {
            sheet
        }
    }

    private var sheet: some View {
        NavigationStack {
            Form {
                if entry.isCardio {
                    Section {
                        stepper("Minutes", value: minutes == 0 ? "–" : fmt(minutes), minus: { minutes = max(0, minutes - 1) }, plus: { minutes += 1 })
                        stepper("Distance (\(entry.distanceUnit ?? "km"))", value: distance == 0 ? "–" : fmt(distance),
                                minus: { distance = max(0, distance - 0.5) }, plus: { distance += 0.5 })
                    }
                } else {
                Picker("Type", selection: $warmup) {
                    Text("Warm-up").tag(true)
                    Text("Work set").tag(false)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                // Takes effect the moment it's tapped (no need to find Save): people expect a switch to just switch.
                .onChange(of: warmup) { _, now in
                    guard startedWarmup != nil, entry.isWarmup != now else { return }
                    store.beginTurn()
                    let r = store.edit(entry.id, isWarmup: now)
                    let ops = store.endTurn()
                    if let r { assistant.show("✓ \(r.exercise): \(r.before) → \(r.after)", ops: ops) }
                }
                Section {
                    // Tap the number to type it (135 → 225 in one go), or nudge it with − / +.
                    typedStepper("Weight (\(entry.unit.rawValue))", field: TextField("–", value: $weight, format: .number).keyboardType(.decimalPad),
                                 minus: { weight = max(0, weight - entry.unit.increment) }, plus: { weight += entry.unit.increment })
                    typedStepper("Reps", field: TextField("–", value: $reps, format: .number).keyboardType(.numberPad),
                                 minus: { reps = max(0, reps - 1) }, plus: { reps += 1 })
                    stepper("Sets", value: "\(sets)", minus: { sets = max(1, sets - 1) }, plus: { sets += 1 })
                }
                }
                Section {
                    Button(role: .destructive) {
                        let r = store.deleteSet(entry)
                        assistant.show(r.text, ops: r.ops)
                        dismiss()
                    } label: {
                        Label(isNew ? "Remove this set" : "Delete set", systemImage: "trash").frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isNew ? "Add a set: " + entry.exercise : entry.exercise).navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isNew)   // swipe-down can't leave a half-added set behind
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if isNew { store.beginTurn(); _ = store.delete(entry.id); _ = store.endTurn(); store.clearUndo() }
                        else if let was = startedWarmup, entry.isWarmup != was {
                            store.beginTurn(); _ = store.edit(entry.id, isWarmup: was); _ = store.endTurn(); assistant.dismiss()
                        }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.fontWeight(.semibold) }
            }
            .onAppear {
                UserDefaults.standard.set(true, forKey: "editedASet")   // they've found it: stop showing the hint
                weight = entry.weight ?? 0; reps = entry.reps ?? 0; sets = entry.setCount
                if startedWarmup == nil { warmup = entry.isWarmup; startedWarmup = entry.isWarmup }
                minutes = entry.minutes ?? 0; distance = entry.distance ?? 0
            }
        }
        .presentationDetents([.large])   // full height, so Delete is never hidden below the fold
    }

    private func typedStepper(_ label: String, field: some View, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
            Spacer()
            Button(action: minus) { Image(systemName: "minus").frame(width: 44, height: 40) }.buttonStyle(.bordered)
            field.font(.title2.weight(.semibold)).monospacedDigit().multilineTextAlignment(.center).frame(width: 72)
                .accessibilityLabel(label)
            Button(action: plus) { Image(systemName: "plus").frame(width: 44, height: 40) }.buttonStyle(.bordered)
        }
    }

    private func stepper(_ label: String, value: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
            Spacer()
            Button(action: minus) { Image(systemName: "minus").frame(width: 44, height: 40) }.buttonStyle(.bordered)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().frame(minWidth: 56)
            Button(action: plus) { Image(systemName: "plus").frame(width: 44, height: 40) }.buttonStyle(.bordered)
        }
    }

    private func save() {
        store.beginTurn()
        // Only send sets when changed, so a numbered set ("Set 2") keeps its number.
        let r = entry.isCardio ? store.edit(entry.id, minutes: minutes, distance: distance)
            : store.edit(entry.id, weight: weight, reps: reps, sets: sets != entry.setCount ? sets : nil, isWarmup: warmup)
        let ops = store.endTurn()
        if let r, r.before != r.after { assistant.show("✓ \(r.exercise): \(r.before) → \(r.after)", ops: ops) }
        dismiss()
    }
}
