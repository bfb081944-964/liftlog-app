import Foundation
import Observation
import StoreKit

/// One-time "Lift Log Pro" unlock (non-consumable in-app purchase).
/// Product ID: <bundle id>.pro — create it in App Store Connect with the same ID.
@MainActor
@Observable
final class ProStore {
    static let freeHistoryDays = 30
    static let freeAITurnsPerDay = 15
    /// Reverse trial: smart messages are unlimited until this many workouts are finished.
    static let trialWorkouts = 5

    private(set) var purchased = UserDefaults.standard.bool(forKey: "isPro")
    /// TestFlight installs (and Xcode builds) get everything, so testers aren't stopped by the free limits.
    static let isTestBuild: Bool = {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
    var isPro: Bool { purchased || Self.isTestBuild }
    private(set) var product: Product?
    private(set) var busy = false
    var showPaywall = false
    var message: String?

    static var productID: String { (Bundle.main.bundleIdentifier ?? "app.liftlog") + ".pro" }
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish(); await self?.refresh() }
            }
        }
        Task { await load(); await refresh() }
    }

    var price: String { product?.displayPrice ?? "$4.99" }

    func load() async {
        product = try? await Product.products(for: [Self.productID]).first
    }

    /// Checks Apple's record of what this Apple ID has bought.
    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil { owned = true }
        }
        setPro(owned)
    }

    func buy() async {
        if product == nil { await load() }
        guard let product else { message = "The App Store isn't available right now. Try again later."; return }
        busy = true; defer { busy = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let t) = verification {
                    await t.finish()
                    setPro(true)
                    showPaywall = false
                } else {
                    message = "Apple couldn't verify the purchase."
                }
            case .pending:
                message = "Purchase pending approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch { message = "Purchase didn't go through. You haven't been charged." }
    }

    func restore() async {
        busy = true; defer { busy = false }
        try? await AppStore.sync()
        await refresh()
        message = isPro ? "Pro restored." : "No Pro purchase found for this Apple ID."
        if isPro { showPaywall = false }
    }

    private func setPro(_ v: Bool) { purchased = v; UserDefaults.standard.set(v, forKey: "isPro") }

    // MARK: Free daily AI allowance (counted on the phone)

    private var todayKey: String { "aiTurns-" + Date.now.formatted(.iso8601.year().month().day()) }
    var aiTurnsLeft: Int { isPro ? .max : max(0, Self.freeAITurnsPerDay - UserDefaults.standard.integer(forKey: todayKey)) }

    /// Free users get smart messages when: still in the trial (fewer than 5 finished workouts), turns left today,
    /// or the allowance ran out during the workout that is still running (never cut off mid-workout).
    func smartAllowed(finishedWorkouts: Int, activeWorkout: UUID?) -> Bool {
        if isPro || finishedWorkouts < Self.trialWorkouts || aiTurnsLeft > 0 { return true }
        guard let activeWorkout else { return false }
        return UserDefaults.standard.string(forKey: "graceWorkout") == activeWorkout.uuidString
    }
    func trialLeft(finishedWorkouts: Int) -> Int { isPro ? 0 : max(0, Self.trialWorkouts - finishedWorkouts) }

    func useAITurn(finishedWorkouts: Int = .max, activeWorkout: UUID? = nil) {
        guard !isPro, finishedWorkouts >= Self.trialWorkouts else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: todayKey) + 1, forKey: todayKey)
        // Ran out during this workout: let them finish it, the limit starts with the next one.
        if aiTurnsLeft == 0, let activeWorkout, UserDefaults.standard.string(forKey: "graceWorkout") == nil
            || UserDefaults.standard.string(forKey: "graceDay") != todayKey {
            UserDefaults.standard.set(activeWorkout.uuidString, forKey: "graceWorkout")
            UserDefaults.standard.set(todayKey, forKey: "graceDay")
        }
    }

    /// Free users see workouts from the last 30 days.
    func visible(_ date: Date) -> Bool { isPro || date > Date.now.addingTimeInterval(-Double(Self.freeHistoryDays) * 86400) }
}
