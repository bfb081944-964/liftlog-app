import Foundation
import Observation
import StoreKit

/// GymTalk Pro: a yearly subscription ($24.99/year, set in App Store Connect).
/// Product ID: <bundle id>.pro.yearly, in a subscription group called "GymTalk Pro".
/// Free forever: logging (on the phone, plus a daily allowance of smart logging), full history, Dashboard, "last time" answers.
/// Pro: the smart coach (any question, advice), unlimited smart logging, the Report and charts, Siri hands-free.
/// Reverse trial: everything is Pro until 5 workouts are finished.
@MainActor
@Observable
final class ProStore {
    static let freeAITurnsPerDay = 40
    /// Reverse trial: everything is Pro until this many workouts are finished.
    static let trialWorkouts = 5

    private(set) var purchased = UserDefaults.standard.bool(forKey: "isPro")
    /// TestFlight installs get everything, so testers aren't stopped by the free limits.
    /// Only when the build was made with tester Pro on (workflow input tester_pro = YES). App Review also gets a sandbox
    /// receipt, so the build sent for review is made with NO and the reviewer sees the real paywall.
    static let isTestBuild: Bool = {
        #if DEBUG
        return true
        #else
        let flag = (Bundle.main.object(forInfoDictionaryKey: "LLTesterPro") as? String ?? "").uppercased() == "YES"
        return flag && Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
    var isPro: Bool { purchased || Self.isTestBuild }
    private(set) var product: Product?
    private(set) var busy = false
    var showPaywall = false
    var message: String?

    static var productID: String { (Bundle.main.bundleIdentifier ?? "app.liftlog") + ".pro.yearly" }
    /// Older one-time unlock, still honoured if anyone bought it.
    static var legacyID: String { (Bundle.main.bundleIdentifier ?? "app.liftlog") + ".pro" }
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish(); await self?.refresh() }
            }
        }
        Task { await load(); await refresh() }
    }

    var price: String { product?.displayPrice ?? "$24.99" }
    var priceLine: String { price + " a year" }

    func load() async {
        product = try? await Product.products(for: [Self.productID]).first
    }

    /// Checks Apple's record of what this Apple ID has: an active (not expired, not refunded) subscription.
    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            if t.productID == Self.legacyID { owned = true }
            // currentEntitlements already leaves out expired subscriptions; it keeps ones in Apple's billing grace period.
            if t.productID == Self.productID { owned = true }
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
        message = isPro ? "Pro restored." : "No Pro subscription found for this Apple ID."
        if isPro { showPaywall = false }
    }

    private func setPro(_ v: Bool) { purchased = v; UserDefaults.standard.set(v, forKey: "isPro") }

    // MARK: What's unlocked

    /// Pro, or still in the free first 5 workouts.
    /// Uses the most workouts ever finished, so deleting workouts doesn't restart the trial.
    func unlocked(finishedWorkouts: Int) -> Bool {
        let most = max(finishedWorkouts, UserDefaults.standard.integer(forKey: "mostFinished"))
        if most > UserDefaults.standard.integer(forKey: "mostFinished") { UserDefaults.standard.set(most, forKey: "mostFinished") }
        return isPro || most < Self.trialWorkouts
    }
    /// The smart coach (questions and advice): Pro and trial only.
    func coachAllowed(finishedWorkouts: Int) -> Bool { unlocked(finishedWorkouts: finishedWorkouts) }
    func trialLeft(finishedWorkouts: Int) -> Int { isPro ? 0 : max(0, Self.trialWorkouts - max(finishedWorkouts, UserDefaults.standard.integer(forKey: "mostFinished"))) }

    // MARK: Free daily smart-logging allowance (counted on the phone; the server has its own cap)

    private var todayKey: String { "aiTurns-" + Date.now.formatted(.iso8601.year().month().day()) }
    var aiTurnsLeft: Int { isPro ? .max : max(0, Self.freeAITurnsPerDay - UserDefaults.standard.integer(forKey: todayKey)) }

    /// Smart logging (for sets the phone can't read by itself): unlimited in the trial and for Pro,
    /// a daily allowance after that, and never cut off during a workout that's running.
    func logAllowed(finishedWorkouts: Int, activeWorkout: UUID?) -> Bool {
        if unlocked(finishedWorkouts: finishedWorkouts) || aiTurnsLeft > 0 { return true }
        guard let activeWorkout else { return false }
        return UserDefaults.standard.string(forKey: "graceWorkout") == activeWorkout.uuidString
    }

    func useAITurn(finishedWorkouts: Int = .max, activeWorkout: UUID? = nil) {
        guard !unlocked(finishedWorkouts: finishedWorkouts) else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: todayKey) + 1, forKey: todayKey)
        // Ran out during this workout: let them finish it, the limit starts with the next one.
        if aiTurnsLeft == 0, let activeWorkout, UserDefaults.standard.string(forKey: "graceWorkout") == nil
            || UserDefaults.standard.string(forKey: "graceDay") != todayKey {
            UserDefaults.standard.set(activeWorkout.uuidString, forKey: "graceWorkout")
            UserDefaults.standard.set(todayKey, forKey: "graceDay")
        }
    }
}
