import Foundation
import SwiftData

// CloudKit-backed SwiftData rules: every stored property has a default,
// relationships are optional, and nothing is marked unique.

enum WeightUnit: String, Codable, CaseIterable, Identifiable {
    case lb, kg
    var id: String { rawValue }
    var increment: Double { self == .kg ? 2.5 : 5 }
}

enum ProgressionStyle: String, Codable, CaseIterable, Identifiable {
    case auto, weight, reps
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: "Auto: reps up to 12, then weight"
        case .weight: "Add weight each time"
        case .reps: "Add reps, keep the weight"
        }
    }
}

enum MuscleGroup: String, Codable, CaseIterable, Identifiable {
    case chest, back, shoulders, arms, legs, core, cardio, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

@Model
final class Workout {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date? = nil
    var isLight: Bool = false
    var autoFinished: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \SetEntry.workout)
    var entries: [SetEntry]? = []

    init(start: Date = .now) { self.start = start }

    var sortedEntries: [SetEntry] { (entries ?? []).sorted { $0.date < $1.date } }
    var isActive: Bool { end == nil }
    var lastActivity: Date { sortedEntries.last?.date ?? start }
}

@Model
final class SetEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var exercise: String = ""
    var isWarmup: Bool = false
    /// Number of identical sets this entry stands for (1 when setNumber is used).
    var sets: Int = 1
    var reps: Int? = nil
    var weight: Double? = nil
    var unitRaw: String = WeightUnit.lb.rawValue
    var setNumber: Int? = nil
    /// Cardio: minutes and/or distance instead of weight and reps.
    var minutes: Double? = nil
    var distance: Double? = nil
    var distanceUnit: String? = nil
    var workout: Workout?

    init(exercise: String, date: Date = .now, isWarmup: Bool = false, sets: Int = 1, reps: Int? = nil,
         weight: Double? = nil, unit: WeightUnit = .lb, setNumber: Int? = nil) {
        self.exercise = exercise
        self.date = date
        self.isWarmup = isWarmup
        self.sets = max(1, sets)
        self.reps = reps
        self.weight = weight
        self.unitRaw = unit.rawValue
        self.setNumber = setNumber
    }

    var unit: WeightUnit {
        get { WeightUnit(rawValue: unitRaw) ?? .lb }
        set { unitRaw = newValue.rawValue }
    }
    var setCount: Int { setNumber != nil ? 1 : max(1, sets) }
    var isCardio: Bool { minutes != nil || distance != nil }
}

/// Per-exercise settings that sync: muscle group, progression style, spoken aliases.
@Model
final class ExerciseInfo {
    var name: String = ""
    var groupRaw: String = MuscleGroup.other.rawValue
    var progressionRaw: String? = nil
    var aliases: [String] = []

    init(name: String, group: MuscleGroup) {
        self.name = name
        self.groupRaw = group.rawValue
    }
    var group: MuscleGroup { MuscleGroup(rawValue: groupRaw) ?? .other }
    var progression: ProgressionStyle? {
        get { progressionRaw.flatMap(ProgressionStyle.init(rawValue:)) }
        set { progressionRaw = newValue?.rawValue }
    }
}
