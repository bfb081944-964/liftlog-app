import SwiftUI

struct PaywallView: View {
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    private var privacyURL: URL { URL(string: Bundle.main.object(forInfoDictionaryKey: "LLPrivacyURL") as? String ?? "") ?? URL(string: "https://www.apple.com/legal/privacy/")! }
    private let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "dumbbell.fill").font(.system(size: 40)).foregroundStyle(Color.okGreen)
                    Text("Get stronger every workout").font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                    Text("Lift Log Pro").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 14) {
                        row("bubble.left.and.text.bubble.right", "Your coach knows every lift", "Ask anything: “what should I do on bench today?”, “how's my squat going?”")
                        row("chart.line.uptrend.xyaxis", "See your strength climb", "The Report and a chart for every lift.")
                        row("airpods", "Hands-free with Siri", "Log with your phone in your pocket.")
                        row("waveform", "Unlimited smart voice", "Say sets any way you like, every workout.")
                    }
                    Text("Always free: logging your sets, your whole history, the Dashboard and “what did I do last time?”.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button { Task { await pro.buy() } } label: {
                        Group { if pro.busy { ProgressView() } else { Text("Get Pro: \(pro.priceLine)") } }
                            .font(.title3.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 56)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).disabled(pro.busy)
                    Text("Lift Log Pro, 1 year, \(pro.price). Renews every year until you cancel. Cancel any time in Settings › your name › Subscriptions, at least 24 hours before it renews.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 16) {
                        Button("Restore") { Task { await pro.restore() } }
                        Link("Terms", destination: termsURL)
                        Link("Privacy", destination: privacyURL)
                    }
                    .font(.footnote)
                    if let m = pro.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                }
                .padding(24)
            }
            .toolbar { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close") }
            .onAppear { pro.message = nil }
            .onChange(of: pro.isPro) { _, on in if on { dismiss() } }
        }
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Color.okGreen).frame(width: 30)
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
                Image(systemName: "lock.fill").foregroundStyle(Color.okGreen)
                Text(text).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer()
                Text("Pro").font(.subheadline.weight(.semibold)).foregroundStyle(Color.okGreen)
            }
        }
        .buttonStyle(.plain)
    }
}
