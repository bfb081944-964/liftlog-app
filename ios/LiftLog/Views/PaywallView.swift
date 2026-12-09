import SwiftUI

struct PaywallView: View {
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "dumbbell.fill").font(.system(size: 40)).foregroundStyle(.green)
                Text("Lift Log Pro").font(.largeTitle.bold())
                Text("One payment. Yours forever.").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 14) {
                    row("waveform", "Unlimited smart voice", "Talk as much as you like, every workout.")
                    row("calendar", "Your full history", "Every workout, not just the last \(ProStore.freeHistoryDays) days.")
                    row("chart.line.uptrend.xyaxis", "Progress charts", "See every lift climb over time.")
                }
                Spacer()
                Button { Task { await pro.buy() } } label: {
                    Group { if pro.busy { ProgressView() } else { Text("Unlock for \(pro.price)") } }
                        .font(.title3.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 56)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).disabled(pro.busy)
                HStack {
                    Button("Restore purchase") { Task { await pro.restore() } }
                    Spacer()
                    Text("One-time purchase. No subscription.").foregroundStyle(.secondary)
                }
                .font(.footnote)
                if let m = pro.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(24)
            .toolbar { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close") }
            .onAppear { pro.message = nil }
        }
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(.green).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(text).foregroundStyle(.secondary) }
        }
    }
}

/// Small "Unlock with Pro" card used where Pro content would be.
struct ProTeaser: View {
    @Environment(ProStore.self) private var pro
    let text: String
    var body: some View {
        Button { pro.showPaywall = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill").foregroundStyle(.green)
                Text(text).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer()
                Text("Pro").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            }
        }
        .buttonStyle(.plain)
    }
}
