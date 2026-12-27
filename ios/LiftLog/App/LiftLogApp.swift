import CloudKit
import SwiftData
import SwiftUI

/// One set of data and helpers shared by the app and by Siri (which may run without the app on screen).
@MainActor
final class AppModel {
    static let shared = AppModel()
    let container: ModelContainer
    let store: LiftStore
    let pro: ProStore
    let assistant: Assistant
    /// Set when the saved workouts couldn't be opened; the app shows a recovery screen instead of crashing.
    let storageError: String?

    private init() {
        let schema = Schema([Workout.self, SetEntry.self, ExerciseInfo.self])
        // Syncs through the person's private iCloud database when available;
        // without iCloud (or when it is full) everything still saves on the phone.
        let cloud = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
        var failure: String? = nil
        if let c = try? ModelContainer(for: schema, configurations: cloud) {
            container = c
        } else {
            do {
                container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
            } catch {
                // Never crash on launch. Open an empty in-memory store and show the recovery screen; the saved file is left untouched.
                failure = error.localizedDescription
                container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
            }
        }
        storageError = failure
        store = LiftStore(context: container.mainContext)
        pro = ProStore()
        assistant = Assistant(store: store, pro: pro)
    }
}

@main
struct LiftLogApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(AppModel.shared.container)
    }
}

/// Builds the shared store, assistant and voice input once.
struct RootView: View {
    @State private var store: LiftStore
    @State private var assistant: Assistant
    @State private var voice = VoiceInput()
    @State private var pro: ProStore
    @State private var showWelcome = false
    @AppStorage("seenWelcome") private var seenWelcome = false
    /// Test builds: show the app as a brand-new user sees it, on a separate empty copy. Real workouts aren't touched.
    @AppStorage("previewNewUser") private var previewNewUser = false
    @State private var preview: PreviewWorld?
    @Environment(\.scenePhase) private var phase

    init() {
        let m = AppModel.shared
        _store = State(initialValue: m.store)
        _pro = State(initialValue: m.pro)
        _assistant = State(initialValue: m.assistant)
    }

    var body: some View {
        if let err = AppModel.shared.storageError {
            StorageRecoveryView(detail: err)
        } else {
            main
        }
    }

    private var main: some View {
        let world = previewNewUser && ProStore.isTestBuild ? preview : nil
        let s = world?.store ?? store
        let a = world?.assistant ?? assistant
        return MainTabs()
            .modelContainer(world?.container ?? AppModel.shared.container)
            .environment(s)
            .environment(a)
            .environment(voice)
            .environment(pro)
            .id(world == nil ? "real" : world!.id.uuidString)   // rebuild every screen when switching
            .overlay(alignment: .top) { if world != nil { PreviewBanner { previewNewUser = false } } }
            .tint(.green)
            .sheet(isPresented: Binding(get: { pro.showPaywall }, set: { pro.showPaywall = $0 })) { PaywallView().environment(pro) }
            .sheet(item: Binding(get: { s.finished }, set: { s.finished = $0 })) { w in
                SummaryView(workout: w).environment(s).environment(pro)
            }
            .sheet(isPresented: Binding(get: { a.askConsent }, set: { _ in })) {
                AIConsentView { a.answerConsent($0) }.interactiveDismissDisabled()
            }
            .onChange(of: previewNewUser) { _, on in
                if on && ProStore.isTestBuild { startPreview() } else { preview = nil }
            }
            .onChange(of: phase) { _, p in
                if p == .active { store.checkAutoFinish(); AutoBackup.runIfDue(store) }
                // The mic can't keep listening in the background; stop cleanly instead of showing a dead mic.
                if p == .background { voice.stop(send: false) }
            }
            .fullScreenCover(isPresented: $showWelcome) { WelcomeView { seenWelcome = true; showWelcome = false }.environment(s) }
            .onAppear {
                store.checkAutoFinish(); AutoBackup.runIfDue(store)
                Milestones.prime(store)
                if previewNewUser {
                    if ProStore.isTestBuild { startPreview(); return } else { previewNewUser = false }
                }
                // Only brand-new users see the welcome; anyone with workouts already knows the app.
                if !seenWelcome {
                    if store.loggedWorkouts().isEmpty { showWelcome = true } else { seenWelcome = true }
                }
            }
    }
}

extension RootView {
    /// A fresh, empty copy of the app's data for "Preview as a new user", then the welcome screens.
    fileprivate func startPreview() {
        preview = PreviewWorld(pro: pro)
        Milestones.resetPreview()
        UserDefaults.standard.removeObject(forKey: "aiConsent.preview")
        UserDefaults.standard.removeObject(forKey: "hideSmartCard.preview")
        Task {
            try? await Task.sleep(for: .milliseconds(700))   // let Settings close first
            showWelcome = true
        }
    }
}

/// An in-memory store and assistant used only while previewing as a new user. Thrown away when it's turned off.
@MainActor
final class PreviewWorld {
    let id = UUID()
    let container: ModelContainer
    let store: LiftStore
    let assistant: Assistant
    init(pro: ProStore) {
        let schema = Schema([Workout.self, SetEntry.self, ExerciseInfo.self])
        container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        // A new user starts with the defaults, and their settings stay separate from the real ones.
        UserDefaults.standard.removeObject(forKey: "unit.preview")
        UserDefaults.standard.removeObject(forKey: "progression.preview")
        store = LiftStore(context: container.mainContext, keySuffix: ".preview")
        assistant = Assistant(store: store, pro: pro)
    }
}

struct PreviewBanner: View {
    let stop: () -> Void
    var body: some View {
        Button(action: stop) {
            HStack(spacing: 6) {
                Image(systemName: "eye.fill")
                Text("Previewing as a new user")
                Text("· Turn off").fontWeight(.semibold)
            }
            .font(.caption).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.orange, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
        .accessibilityLabel("Previewing as a new user. Tap to turn off.")
    }
}

/// One-time question before anything is sent to the AI (App Store guideline 5.1.2(i)).
/// Says plainly what each choice gets you, and exactly what is sent where.
struct AIConsentView: View {
    let answer: (Bool) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "waveform.and.mic").font(.largeTitle).foregroundStyle(Color.okGreen)
                Text("Turn on smart voice?").font(.title2.weight(.bold))
                VStack(alignment: .leading, spacing: 12) {
                    row("Say it any way you like", "“did bench, three sets of ten at one thirty-five”")
                    row("Fix mistakes by voice", "“no, that was 8 reps”")
                    row("Ask about your training", "“what did I do on squats last time?”")
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                Text("Simple mode works without AI, but only understands plain sets like “bench 3 sets of 10 at 135”, and can't answer questions or fix sets by voice.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("Smart voice sends what you say, and the workout history needed to answer (exercises, sets, weights, dates), to our server and to Anthropic's Claude AI. Nothing is stored on our server, and no name or account is sent. You can change this any time in Settings → Voice.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button { answer(true) } label: { Text("Turn on smart voice").fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 52) }
                    .buttonStyle(.borderedProminent).tint(.green)
                Button { answer(false) } label: { Text("Use simple mode").frame(maxWidth: .infinity).frame(height: 40) }
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 8)
            .background(.bar)
        }
        .presentationDetents([.large])
    }

    private func row(_ title: String, _ example: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.okGreen)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(example).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Shown instead of crashing if the saved workouts can't be opened (for example after a bad update).
struct StorageRecoveryView: View {
    let detail: String
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 48)).foregroundStyle(.orange)
            Text("GymTalk couldn't open your workouts").font(.title2.weight(.bold)).multilineTextAlignment(.center)
            Text("Your data hasn't been deleted. It's still on this iPhone and in iCloud. Please update GymTalk from the App Store or TestFlight, then open it again. Weekly backups are in the Files app: On My iPhone › GymTalk.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Text(detail).font(.caption2).foregroundStyle(.tertiary).multilineTextAlignment(.center)
        }
        .padding(32)
    }
}

/// Saves a backup file once a week to Files › On My iPhone › GymTalk, and keeps the last 4.
@MainActor
enum AutoBackup {
    static func runIfDue(_ store: LiftStore) {
        let last = UserDefaults.standard.object(forKey: "lastAutoBackup") as? Date ?? .distantPast
        guard Date.now.timeIntervalSince(last) > 7 * 86400, !store.allEntries().isEmpty,
              let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let name = "GymTalk backup " + Date.now.formatted(.iso8601.year().month().day()) + ".json"
        do {
            try Backup.export(store).write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
            UserDefaults.standard.set(Date.now, forKey: "lastAutoBackup")
            let old = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            let backups = old.filter { $0.lastPathComponent.hasPrefix("GymTalk backup ") || $0.lastPathComponent.hasPrefix("Lift Log backup ") }.sorted { $0.lastPathComponent.suffix(15) > $1.lastPathComponent.suffix(15) }  // newest date first (the name ends in yyyy-mm-dd.json)
            for f in backups.dropFirst(4) { try? FileManager.default.removeItem(at: f) }
        } catch { }
    }
}


/// iCloud status, for a gentle note in Settings and on first run.
enum CloudStatus {
    static func check() async -> String? {
        guard let status = try? await CKContainer.default().accountStatus() else { return "iCloud status unknown. Workouts are saved on this iPhone." }
        switch status {
        case .available: return nil
        case .noAccount: return "You're not signed in to iCloud, so workouts are saved on this iPhone only."
        case .restricted, .temporarilyUnavailable: return "iCloud isn't available right now. Workouts are saved on this iPhone and will sync later."
        default: return "Workouts are saved on this iPhone. They'll sync when iCloud is available."
        }
    }
}
