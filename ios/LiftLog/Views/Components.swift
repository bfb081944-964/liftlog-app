import SwiftUI

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

/// One tappable set, e.g. "125×12", warm-ups small and grey.
struct SetChip: View {
    let entry: SetEntry
    @AppStorage("unit") private var defaultUnit = "lb"
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if entry.isCardio {
                Text(Progress.compact([entry])).font(.title3.weight(.semibold)).monospacedDigit()
            } else {
            if entry.isWarmup { Text("warm-up").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            Text((entry.weight.map(fmt) ?? "BW") + (entry.reps.map { " × \($0)" } ?? ""))
                .font(entry.isWarmup ? .body : .title2.weight(.semibold))
                .foregroundStyle(entry.isWarmup ? .secondary : .primary)
                .monospacedDigit()
            if entry.weight != nil, entry.unit.rawValue != defaultUnit { Text(entry.unit.rawValue).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            if entry.setCount > 1 { Text("× \(entry.setCount) sets").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            }
        }
        .padding(.leading, 12).padding(.trailing, 22).padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        // Looks like something you can tap: a thin outline and a small pencil in the corner.
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1) }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "pencil").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.okGreen).padding(5)
        }
        .accessibilityLabel(LiftStore.text(entry))
        .accessibilityHint("Tap to change or delete")
    }
}

/// Under the sets: only what the line above doesn't already say (a light day in between, or a first time).
struct TargetLines: View {
    @Environment(LiftStore.self) private var store
    let exercise: String
    let today: [SetEntry]
    let workout: Workout?

    var body: some View {
        let t = store.target(exercise, skip: workout)
        VStack(alignment: .leading, spacing: 2) {
            if let a = t.any {
                // The "To beat" line above already shows the last full workout; only add a light day that came after it.
                if a.isLight || t.regular == nil || workout?.isLight == true {
                    Text("Last\(a.isLight ? " (light day)" : ""), \(store.day(a.date)): \(Progress.summary(a.entries))").foregroundStyle(.secondary)
                }
            } else {
                Text("First time logging this.").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
    }
}

/// Above the sets: what to beat from last time, or a cheer once it's beaten.
struct BeatLine: View {
    @Environment(LiftStore.self) private var store
    let exercise: String
    let today: [SetEntry]
    let workout: Workout?

    var body: some View {
        let t = store.target(exercise, skip: workout)
        let work = today.filter { !$0.isWarmup }
        let up = (t.regular != nil && !work.isEmpty) ? Progress.compare(work, t.regular!.entries) : ""
        if workout?.isLight == true {
            Text("Light day: targets stay the same.").font(.subheadline).foregroundStyle(.secondary)
        } else if up.hasPrefix("+") {
            Text("▲ \(up) vs last time. You beat it 💪").font(.body.weight(.bold)).foregroundStyle(Color.okGreen)
        } else if let r = t.regular {
            VStack(alignment: .leading, spacing: 2) {
                let when: String = " · last full workout, " + store.day(r.date)
                (Text("To beat: ").bold().foregroundColor(Color.okGreen) + Text(Progress.beatText(r.entries)) + Text(when).foregroundColor(.secondary))
                if !t.text.isEmpty { Text(t.text).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

extension View {
    /// The talk bar sits above the tab bar on every screen.
    func withTalkBar() -> some View { safeAreaInset(edge: .bottom, spacing: 0) { TalkBar() } }
}

extension Color {
    /// Green for text and icons: darker in light mode so it reads at arm's length (WCAG AA), Apple's green in dark mode.
    static let okGreen = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1) : UIColor(red: 0.12, green: 0.48, blue: 0.20, alpha: 1) })
}
