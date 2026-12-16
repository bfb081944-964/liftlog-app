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

    private init() {
        let schema = Schema([Workout.self, SetEntry.self, ExerciseInfo.self])
        // Syncs through the person's private iCloud database when available;
        // without iCloud (or when it is full) everything still saves on the phone.
        let cloud = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
        if let c = try? ModelContainer(for: schema, configurations: cloud) {
            container = c
        } else {
            container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
        }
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
    @Environment(\.scenePhase) private var phase

    init() {
        let m = AppModel.shared
        _store = State(initialValue: m.store)
        _pro = State(initialValue: m.pro)
        _assistant = State(initialValue: m.assistant)
    }

    var body: some View {
        MainTabs()
            .environment(store)
            .environment(assistant)
            .environment(voice)
            .environment(pro)
            .tint(.green)
            .sheet(isPresented: Binding(get: { pro.showPaywall }, set: { pro.showPaywall = $0 })) { PaywallView().environment(pro) }
            .sheet(item: Binding(get: { store.finished }, set: { store.finished = $0 })) { w in
                SummaryView(workout: w).environment(store)
            }
            .onChange(of: phase) { _, p in if p == .active { store.checkAutoFinish() } }

            .onAppear { store.checkAutoFinish() }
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
