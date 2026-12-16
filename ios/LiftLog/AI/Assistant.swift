import Foundation
import Observation
import Security

/// Sends what the person said to the Lift Log server (which talks to Claude),
/// runs Claude's tool calls against the local store, and returns the reply.
/// Falls back to the offline reader when there is no connection.
@MainActor
@Observable
final class Assistant {
    struct Reply: Identifiable { let id = UUID(); var heard: String; var text: String; var ops: [LiftStore.Op]; var thinking = false; var upsell = false; var win = "" }
    struct Exchange: Codable { var q: String; var a: String; var t: Date }

    private let store: LiftStore
    private let pro: ProStore
    private(set) var reply: Reply?
    private(set) var busy = false
    private(set) var recent: [Exchange] = []
    /// Text to put in the typing box for the person to edit and send (from a tapped example).
    var draft: String?

    static let baseURL: URL = {
        let s = Bundle.main.object(forInfoDictionaryKey: "LLApiBaseURL") as? String ?? ""
        return URL(string: s.isEmpty ? "https://api.example.com" : s)!
    }()

    init(store: LiftStore, pro: ProStore) {
        self.store = store
        self.pro = pro
        if let d = UserDefaults.standard.data(forKey: "recent"), let r = try? JSONDecoder().decode([Exchange].self, from: d) { recent = r }
    }

    func dismiss() { if !busy { reply = nil } }

    func undoReply() {
        guard let r = reply, !r.ops.isEmpty else { return }
        store.undo(r.ops)
        reply = Reply(heard: r.heard, text: "Undone.", ops: [])
    }

    func show(_ text: String, ops: [LiftStore.Op] = [], heard: String = "") { reply = Reply(heard: heard, text: text, ops: ops) }

    func send(_ raw: String, speak force: Bool = false, quiet: Bool = false) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        busy = true
        reply = Reply(heard: text, text: "", ops: [], thinking: true)
        store.beginTurn()
        var answer: String
        var upsell = false
        if !pro.smartAllowed(finishedWorkouts: store.finishedWorkouts.count, activeWorkout: store.active?.id) {
            answer = store.offlineReply(text)
            upsell = true
        } else {
            do {
                answer = try await converse(text)
                pro.useAITurn(finishedWorkouts: store.finishedWorkouts.count, activeWorkout: store.active?.id)
            } catch AIError.limit {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(text) + " (Daily AI limit reached, so I used simple mode.)"
            } catch AIError.network {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(text)
            } catch let e as URLError where ([.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dataNotAllowed] as [URLError.Code]).contains(e.code) {
                answer = store.turnHasChanges ? "Saved." : store.offlineReply(text)
            } catch {
                answer = store.turnHasChanges ? "Saved." : "Something went wrong on our server. Nothing was saved, please try again."
            }
        }
        let ops = store.endTurn()
        // Celebrate beating last time, worked out on the phone so it never depends on the model's wording.
        let added = ops.compactMap { op -> UUID? in if case .added(let id) = op { return id } else { return nil } }
        let win = store.wins(added).joined(separator: "\n")
        if ["Saved.", "Saved", "Done.", "Done"].contains(answer), let last = added.last.flatMap({ store.entry($0) }) {
            answer = "✓ \(last.exercise): \(LiftStore.setText(last))."
        }
        recent.append(Exchange(q: text, a: answer, t: .now))
        recent = Array(recent.suffix(20))
        if let d = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(d, forKey: "recent") }
        reply = Reply(heard: text, text: answer, ops: ops, upsell: upsell, win: win)
        if !quiet { Speaker.shared.say(win.isEmpty ? answer : answer + "\n" + win, force: force) }
        busy = false
    }

    // MARK: Claude conversation with local tools

    enum AIError: Error { case network, limit, server }

    private func converse(_ text: String) async throws -> String {
        var messages: [[String: Any]] = []
        // Only the last exchange, and only if it was in the last 15 minutes: enough for "make that 3 sets",
        // without old (possibly wrong) replies confusing the next answer.
        for e in recent.suffix(4) where Date.now.timeIntervalSince(e.t) < 15 * 60 { messages.append(["role": "user", "content": e.q]); messages.append(["role": "assistant", "content": e.a]) }
        messages.append(["role": "user", "content": text])
        for _ in 0..<6 {
            let res = try await post("/v1/chat", ["messages": messages, "context": store.aiContext()])
            let content = res["content"] as? [[String: Any]] ?? []
            let uses = content.filter { $0["type"] as? String == "tool_use" }
            if (res["stop_reason"] as? String) != "tool_use" || uses.isEmpty {
                let t = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: " ")
                return t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Done." : t
            }
            // Echo exactly what the server sent (it already drops what the current model does not need back).
            messages.append(["role": "assistant", "content": content])
            var results: [[String: Any]] = []
            for u in uses {
                let out = store.runTool(u["name"] as? String ?? "", u["input"] as? [String: Any] ?? [:])
                let json = (try? JSONSerialization.data(withJSONObject: out)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                results.append(["type": "tool_result", "tool_use_id": u["id"] as? String ?? "", "content": String(json.prefix(3500))])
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
        var req = URLRequest(url: Self.baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.timeoutInterval = 40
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
                                kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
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
