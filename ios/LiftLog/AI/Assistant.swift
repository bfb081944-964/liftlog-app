import Foundation
import Observation
import Security

/// Sends what the person said to the GymTalk server (which talks to Claude),
/// runs Claude's tool calls against the local store, and returns the reply.
/// Falls back to the offline reader when there is no connection.
@MainActor
@Observable
final class Assistant {
    struct Reply: Identifiable { let id = UUID(); var heard: String; var text: String; var ops: [LiftStore.Op]; var thinking = false; var upsell = ""; var win = ""; var offerSmart = false }
    struct Exchange: Codable { var q: String; var a: String; var t: Date }

    private let store: LiftStore
    private let pro: ProStore
    private(set) var reply: Reply?
    private(set) var busy = false
    private(set) var recent: [Exchange] = []
    /// Text to put in the typing box for the person to edit and send (from a tapped example).
    var draft: String?
    /// Goes up each time sets are saved, for a tap you can feel (TalkBar).
    private(set) var savedCount = 0
    /// True while the one-time "Smart voice uses AI" question is showing (App Store guideline 5.1.2(i)).
    var askConsent = false
    private var pendingText: String?
    /// "" = not asked yet, "yes", "no".
    nonisolated static var consent: String { UserDefaults.standard.string(forKey: consentKey) ?? "" }
    /// "Preview as a new user" keeps its own answer, so the preview asks like a fresh install.
    nonisolated static var consentKey: String { UserDefaults.standard.bool(forKey: "previewNewUser") ? "aiConsent.preview" : "aiConsent" }
    nonisolated static func setConsent(_ yes: Bool) { UserDefaults.standard.set(yes ? "yes" : "no", forKey: consentKey) }

    /// From a simple-mode reply: show the smart voice question again, then redo what they just said if they turn it on.
    func offerSmartVoice(_ text: String) {
        reply = nil
        pendingText = text
        askConsent = true
    }

    func answerConsent(_ yes: Bool) {
        Self.setConsent(yes)
        askConsent = false
        if let t = pendingText, !t.isEmpty { pendingText = nil; Task { await send(t) } } else { pendingText = nil }
    }

    /// The GymTalk server. Only https; if the build has none, smart features stay off (simple mode) rather than sending anywhere else.
    static let baseURL: URL? = {
        let s = Bundle.main.object(forInfoDictionaryKey: "LLApiBaseURL") as? String ?? ""
        guard s.hasPrefix("https://"), let u = URL(string: s) else { return nil }
        return u
    }()

    init(store: LiftStore, pro: ProStore) {
        self.store = store
        self.pro = pro
        if let d = UserDefaults.standard.data(forKey: "recent"), let r = try? JSONDecoder().decode([Exchange].self, from: d) { recent = r }
    }

    func dismiss() { if !busy { reply = nil } }
    func clearRecent() { recent = []; reply = nil }
    /// Clears this reply only if it is still the one showing.
    func dismiss(_ id: UUID) { if !busy, reply?.id == id { reply = nil } }

    func undoReply() {
        guard let r = reply, !r.ops.isEmpty else { return }
        store.undo(r.ops)
        reply = Reply(heard: r.heard, text: "Undone.", ops: [])
    }

    /// "That's not what I said": undo what was logged and open the typing box with the words heard, to correct and send.
    func fixReply() {
        guard let r = reply else { return }
        if !r.ops.isEmpty { store.undo(r.ops) }
        // Drop the misheard exchange so the coach doesn't act on it later.
        if recent.last?.q == r.heard { recent.removeLast() }
        reply = nil
        draft = r.heard
        VoiceLog.shared.fixingLast()
    }

    func show(_ text: String, ops: [LiftStore.Op] = [], heard: String = "") { reply = Reply(heard: heard, text: text, ops: ops) }

    func send(_ raw: String, speak force: Bool = false, quiet: Bool = false) async {
        let heardRaw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Fix common mishearings ("10 wraps walnut set") before anything reads it; the voice log keeps what was heard.
        let text = OfflineParser.fixHeard(heardRaw)
        guard !text.isEmpty, !busy else { return }
        // Ask once before anything is sent to the AI. Siri (quiet) can't show the question, so it uses simple mode until then.
        busy = true
        reply = Reply(heard: text, text: "", ops: [], thinking: true)
        store.beginTurn()
        var answer: String
        var upsell = ""
        var offerSmart = false
        var route = "phone"
        let finished = store.finishedWorkouts.count
        let coach = LiftStore.isQuestion(text)
        if let r = store.voiceResume(text) {
            // "I'm not done" / "resume my workout": handled on the phone, no AI needed.
            answer = r
        } else if let r = store.voiceCoverage(text) {
            // "Which muscle groups haven't I trained this week?": answered on the phone, works in simple mode too.
            answer = r
        } else if let r = store.quickVoice(text) {
            // "undo", "same again", "9 reps": instant on the phone in every mode.
            answer = r
        } else if let quick = store.fastLog(store.withCurrentExercise(text)) {
            // Plain, clear sets are logged on the phone: instant, offline, no AI cost.
            answer = quick
        } else if Self.consent.isEmpty, !quiet {
            // Ask once before anything is sent to the AI. Siri (quiet) can't show the question, so it uses simple mode until then.
            _ = store.endTurn(); reply = nil; busy = false
            pendingText = text; askConsent = true
            return
        } else if Self.consent != "yes" {
            route = "simple"
            answer = store.offlineReply(store.withCurrentExercise(text))
            // They chose simple mode, and this needed more (a question, a fix, words it didn't follow): offer smart voice right here.
            offerSmart = !quiet && (coach || !store.turnHasChanges)
        } else if coach && !pro.coachAllowed(finishedWorkouts: finished) {
            // Free plan: questions get the simple on-phone answer (last time, targets); Pro answers anything.
            route = "simple"
            answer = store.offlineReply(store.withCurrentExercise(text))
            upsell = "That's the simple answer. GymTalk Pro answers any question about your training and coaches your next workout."
        } else if !coach && !pro.logAllowed(finishedWorkouts: finished, activeWorkout: store.active?.id) {
            route = "simple"
            answer = store.offlineReply(store.withCurrentExercise(text))
            upsell = "You've used today's free smart logging, so I used simple mode. Pro makes it unlimited."
        } else {
            route = "smart"
            do {
                answer = try await converse(text, mode: coach ? "coach" : "log")
                if !coach { pro.useAITurn(finishedWorkouts: finished, activeWorkout: store.active?.id) }
            } catch AIError.limit {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(store.withCurrentExercise(text)) + " (Daily AI limit reached, so I used simple mode.)"
            } catch AIError.network {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(store.withCurrentExercise(text))
            } catch let e as URLError where ([.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dataNotAllowed] as [URLError.Code]).contains(e.code) {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(store.withCurrentExercise(text))
            } catch {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(store.withCurrentExercise(text)) + " (Our server is busy, so I used simple mode.)"
            }
        }
        let ops = store.endTurn()
        store.focus = nil   // "Fix by voice" applies to one thing said, then normal logging resumes
        // Celebrate beating last time, worked out on the phone so it never depends on the model's wording.
        let added = ops.compactMap { op -> UUID? in if case .added(let id) = op { return id } else { return nil } }
        // A set is a warm-up only when they say so. Never carried over from an earlier set or guessed by the AI.
        if !RX.test("warm", text.lowercased()) {
            var fixed = false
            for e in added.compactMap({ store.entry($0) }) where e.isWarmup { e.isWarmup = false; fixed = true }
            if fixed { store.save(); answer = answer.replacingOccurrences(of: "warm-up ", with: "").replacingOccurrences(of: "Warm-up ", with: "") }
        }
        let won = store.wins(added)
        if ["Saved.", "Saved", "Done.", "Done"].contains(answer) {
            // One short line per exercise just logged: "✓ Bench press: 155 × 6 lb."
            var lines: [String] = [], seen: [String] = []
            for e in added.reversed().compactMap({ store.entry($0) }) where !seen.contains(e.exercise) {
                seen.append(e.exercise); lines.insert("✓ \(e.exercise): " + (e.isWarmup ? "warm-up " : "") + LiftStore.setText(e) + ".", at: 0)
            }
            if !lines.isEmpty { answer = lines.joined(separator: "\n") }
        }
        // The win line already says "+5 lb vs last time", so don't say it twice.
        if !won.isEmpty {
            answer = answer.replacingOccurrences(of: #" ?[+−][^\n]*?vs last (time|regular)[^.\n]*\."#, with: "", options: .regularExpression)
        }
        let single = won.count == 1 && answer.contains(won[0].exercise)
        let win = won.map { "▲ " + (single ? "" : "\($0.exercise) ") + "\($0.change) vs last time. You beat it 💪" }.joined(separator: "\n")
        recent.append(Exchange(q: text, a: answer, t: .now))
        recent = Array(recent.suffix(20))
        if let d = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(d, forKey: "recent") }
        reply = Reply(heard: text, text: answer, ops: ops, upsell: upsell, win: win, offerSmart: offerSmart)
        let logged = added.compactMap { store.entry($0) }
        // Not while previewing as a new user: that copy is thrown away.
        if store.keySuffix.isEmpty { VoiceLog.shared.add(heard: heardRaw, route: route, reply: answer, setIDs: added,
                            saved: logged.map { $0.exercise + " " + ($0.isWarmup ? "warm-up " : "") + LiftStore.setText($0) }) }
        if !added.isEmpty { savedCount += 1 }
        if !quiet { Speaker.shared.say(win.isEmpty ? answer : answer + "\n" + win, force: force) }
        busy = false
    }

    // MARK: Claude conversation with local tools

    enum AIError: Error { case network, limit, server }

    private func converse(_ text: String, mode: String) async throws -> String {
        var messages: [[String: Any]] = []
        // Only the last exchange, and only if it was in the last 15 minutes: enough for "make that 3 sets",
        // without old (possibly wrong) replies confusing the next answer.
        for e in recent.suffix(4) where Date.now.timeIntervalSince(e.t) < 15 * 60 { messages.append(["role": "user", "content": e.q]); messages.append(["role": "assistant", "content": e.a]) }
        messages.append(["role": "user", "content": text])
        for _ in 0..<6 {
            let res = try await post("/v1/chat", ["messages": messages, "context": store.aiContext(), "mode": mode])
            let content = res["content"] as? [[String: Any]] ?? []
            let uses = content.filter { $0["type"] as? String == "tool_use" }
            if (res["stop_reason"] as? String) != "tool_use" || uses.isEmpty {
                let t = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: " ")
                return t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Done." : t
            }
            // Echo exactly what the server sent (it already drops what the current model does not need back).
            messages.append(["role": "assistant", "content": content])
            var results: [[String: Any]] = []
            var needsModel = false
            for u in uses {
                let name = u["name"] as? String ?? ""
                let out = store.runTool(name, u["input"] as? [String: Any] ?? [:])
                let json = (try? JSONSerialization.data(withJSONObject: out)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                if name != "log_sets" || json.contains("not_saved") { needsModel = true }
                results.append(["type": "tool_result", "tool_use_id": u["id"] as? String ?? "", "content": String(json.prefix(3500))])
            }
            // Just logging sets: the app writes "✓ Bench press: 155 × 6 lb." itself, so skip a second AI call (faster, half the cost).
            if !needsModel {
                let said = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return said.contains("?") ? said : "Saved."
            }
            messages.append(["role": "user", "content": results])
        }
        return "Done."
    }

    // MARK: Networking

    private var installID: String {
        if let s = UserDefaults.standard.string(forKey: "installID") { return s }
        let s = UUID().uuidString; UserDefaults.standard.set(s, forKey: "installID"); return s
    }

    private func token() async throws -> String {
        if let t = Keychain.get("apiToken") { return t }
        let r = try await request("/v1/register", ["install_id": installID], auth: nil)
        guard let t = r["token"] as? String else { throw AIError.server }
        Keychain.set("apiToken", t)
        return t
    }

    private func post(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        do { return try await request(path, body, auth: try await token()) }
        catch let e as HTTPStatus where e.code == 401 {
            Keychain.delete("apiToken")
            return try await request(path, body, auth: try await token())
        }
    }

    struct HTTPStatus: Error { let code: Int }

    private func request(_ path: String, _ body: [String: Any], auth: String?) async throws -> [String: Any] {
        guard let base = Self.baseURL else { throw AIError.network }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.timeoutInterval = 12   // a weak gym signal shouldn't freeze the mic; simple mode takes over
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let auth { req.setValue("Bearer " + auth, forHTTPHeaderField: "Authorization"); req.setValue(installID, forHTTPHeaderField: "X-Install-Id") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AIError.limit }
        guard code == 200 else { throw HTTPStatus(code: code) }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

/// Minimal Keychain wrapper for the server token.
enum Keychain {
    static func set(_ key: String, _ value: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func delete(_ key: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key] as CFDictionary)
    }
}
