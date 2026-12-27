import SwiftUI

/// The one way in: a big mic button. Tap, talk, pause, done.
/// A keyboard button lets you type instead. Replies appear as a card above it.
struct TalkBar: View {
    @Environment(Assistant.self) private var assistant
    @Environment(VoiceInput.self) private var voice
    @Environment(LiftStore.self) private var store
    @State private var typing = false
    @State private var typed = ""
    @State private var showRecent = false
    @AppStorage("handsFreeMic") private var handsFree = true
    /// Opened by the green mic: the person speaks with the iPhone keyboard's mic and we send after a pause.
    @State private var dictating = false
    @State private var sendAt: Date?
    @State private var lastTypedAt: Date = .distantPast
    @State private var autoSend: Task<Void, Never>?
    static let pause: Double = 3.0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            if voice.isListening {
                // Live words while speaking, big enough to read at arm's length.
                VStack(alignment: .leading, spacing: 6) {
                    Label("Listening…", systemImage: "waveform").font(.footnote.weight(.semibold)).foregroundStyle(Color.okGreen)
                    Text(voice.transcript.isEmpty ? "Say your set" : voice.transcript)
                        .font(.title3.weight(.medium)).foregroundStyle(voice.transcript.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    if let at = voice.sendAt {
                        // Countdown after a pause, like the web version: keep talking to add more, or tap stop to send now.
                        TimelineView(.animation) { ctx in
                            let left = max(0, at.timeIntervalSince(ctx.date))
                            ProgressView(value: VoiceInput.pause - left, total: VoiceInput.pause).tint(.green)
                        }
                        Text("Keep talking to add more, or tap ↑ to send now").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            } else if dictating {
                // Keyboard dictation: Apple's most accurate mic. Same pause-and-send as the web version.
                VStack(alignment: .leading, spacing: 6) {
                    if typed.isEmpty {
                        Label("Tap 🎤 on the keyboard and say your set", systemImage: "keyboard").font(.headline).foregroundStyle(Color.okGreen)
                        Text("It sends by itself when you stop talking.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(typed).font(.title3.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        if let at = sendAt {
                            TimelineView(.animation) { ctx in
                                let left = max(0, at.timeIntervalSince(ctx.date))
                                ProgressView(value: Self.pause - left, total: Self.pause).tint(.green)
                            }
                        }
                        Text("Keep talking to add more, or tap ↑ to send now").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            } else if let r = assistant.reply { ReplyCard(reply: r, showRecent: $showRecent) }
            HStack(spacing: 12) {
                Button { micTapped() } label: {
                    let sending = voice.isListening || (dictating && !typed.isEmpty)
                    ZStack {
                        Circle().fill(sending ? Color.blue : Color.green)
                            .scaleEffect(voice.isListening ? 1 + CGFloat(voice.level) * 0.25 : 1)
                            .animation(.easeOut(duration: 0.1), value: voice.level)
                        Image(systemName: sending ? "arrow.up" : "mic.fill").font(.title2.weight(.semibold)).foregroundStyle(.white)
                    }
                    .frame(width: 56, height: 56)
                }
                .accessibilityLabel(voice.isListening || (dictating && !typed.isEmpty) ? "Send" : "Talk")
                .disabled(assistant.busy)

                if typing {
                    TextField(dictating ? "Tap 🎤 on the keyboard" : "Log a set or ask", text: $typed)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { sendTyped() }
                        .padding(.horizontal, 14).frame(height: 48)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                } else {
                    // "Say your next set" does what it says: tapping it starts the mic. The keyboard icon is for typing.
                    Button { if !voice.isListening && !assistant.busy { micTapped() } } label: {
                        Text(prompt).font(.body).foregroundStyle(voice.isListening ? .primary : .secondary)
                            .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    // While listening this throws the recording away; otherwise it switches to typing.
                    if voice.isListening { voice.stop(send: false) }
                    else if typing { closeTyping() }
                    else { typing = true; focused = true }
                } label: {
                    Image(systemName: typing || voice.isListening ? "xmark" : "keyboard").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel(voice.isListening ? "Cancel, don't send" : typing ? "Close keyboard" : "Type instead")
            }
            if voice.state == .denied {
                Text("Turn on Microphone and Speech Recognition for GymTalk in Settings, or tap the keyboard to type.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
        .background(.bar)
        .sheet(isPresented: $showRecent) { RecentView() }
        // A tap you can feel when a set is saved, so you don't have to look.
        .sensoryFeedback(.success, trigger: assistant.savedCount)
        .onChange(of: typed) { old, t in
            // Dictation fills the box in bursts; send once it has been quiet for 3 seconds.
            // Typing letter by letter never sends by itself (tap ↑ or Send), and neither does a word picked
            // from the keyboard's suggestions right after typing. A lone "." or space from dictation keeps the countdown.
            let delta = t.count - old.count
            if delta == 1, let c = t.last {
                if c.isLetter || c.isNumber { lastTypedAt = .now; autoSend?.cancel(); autoSend = nil; sendAt = nil }
                return
            }
            autoSend?.cancel(); sendAt = nil
            guard dictating, !t.trimmingCharacters(in: .whitespaces).isEmpty, Date.now.timeIntervalSince(lastTypedAt) > 4 else { return }
            sendAt = Date.now.addingTimeInterval(Self.pause)
            autoSend = Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.pause))
                guard !Task.isCancelled else { return }
                sendTyped()
            }
        }
        .onChange(of: assistant.draft) { _, d in
            guard let d else { return }
            typed = d; typing = true; focused = true; assistant.draft = nil
        }
    }

    private func micTapped() {
        if dictating { if typed.trimmingCharacters(in: .whitespaces).isEmpty { focused = true } else { sendTyped() } }
        else if handsFree || voice.isListening {
            Task { voice.hints = store.recentNames(45); await voice.toggle { text in Task { await assistant.send(text) } } }
        } else { dictating = true; typing = true; focused = true }
    }

    private func sendTyped() {
        autoSend?.cancel(); autoSend = nil; sendAt = nil
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        typed = ""; typing = false; dictating = false; focused = false
        if !t.isEmpty { Task { await assistant.send(t) } }
    }

    private func closeTyping() {
        autoSend?.cancel(); autoSend = nil; sendAt = nil
        typed = ""; typing = false; dictating = false; focused = false
    }

    private var prompt: String {
        if voice.isListening { return voice.transcript.isEmpty ? "Listening…" : voice.transcript }
        if assistant.busy { return "Thinking…" }
        if store.focus != nil { return "Tap the mic and say the change" }
        _ = store.revision
        return store.active == nil ? "Say a set or ask a question" : "Say your next set"
    }
}

struct ReplyCard: View {
    @Environment(Assistant.self) private var assistant
    @Environment(ProStore.self) private var pro
    let reply: Assistant.Reply
    @Binding var showRecent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Exactly what the mic heard, so a mishearing is easy to spot (and fix with "Fix words" below).
            if !reply.heard.isEmpty {
                Text("Heard: “\(reply.heard)”").font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    .accessibilityLabel("Heard: \(reply.heard)")
            }
            if reply.thinking { ProgressView().frame(maxWidth: .infinity, alignment: .leading) }
            else { Text(reply.text).font(.body).fixedSize(horizontal: false, vertical: true) }
            if !reply.win.isEmpty {
                Text(reply.win).font(.body.weight(.bold)).foregroundStyle(Color.okGreen).fixedSize(horizontal: false, vertical: true)
            }
            if !reply.upsell.isEmpty {
                Text(reply.upsell)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if reply.offerSmart && !reply.thinking {
                Button { assistant.offerSmartVoice(reply.heard) } label: {
                    Label("Turn on smart voice to do this", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 40)
                }
                .buttonStyle(.borderedProminent).tint(.green)
                .accessibilityHint("Smart voice understands questions and fixes. It asks before turning on.")
            }
            if !reply.thinking {
                // Each button is a full 44 pt tall so it's easy to hit with sweaty hands between sets.
                HStack(spacing: 18) {
                    if !reply.ops.isEmpty { Button("Undo") { assistant.undoReply() }.frame(minHeight: 44) }
                    if !reply.heard.isEmpty { Button("Fix words") { assistant.fixReply() }.frame(minHeight: 44) }
                    if !reply.upsell.isEmpty { Button("Unlock Pro") { pro.showPaywall = true }.frame(minHeight: 44) }
                    Button("Past answers") { showRecent = true }.frame(minHeight: 44)
                    Spacer()
                    Button { assistant.dismiss() } label: {
                        Image(systemName: "xmark").foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Close")
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        // A logged set is confirmed in one glance, then the card clears itself. Answers to questions stay until closed.
        .task(id: reply.id) {
            guard !reply.thinking, !reply.ops.isEmpty, reply.upsell.isEmpty, !reply.text.contains("?") else { return }
            try? await Task.sleep(for: .seconds(12))   // long enough to read it and tap Fix words
            guard !Task.isCancelled else { return }
            withAnimation { assistant.dismiss(reply.id) }
        }
    }
}

struct RecentView: View {
    @Environment(Assistant.self) private var assistant
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(assistant.recent.reversed(), id: \.t) { e in
                VStack(alignment: .leading, spacing: 4) {
                    Text("“\(e.q)”").font(.footnote).foregroundStyle(.secondary)
                    Text(e.a)
                }
            }
            .overlay { if assistant.recent.isEmpty { ContentUnavailableView("Nothing yet", systemImage: "waveform") } }
            .navigationTitle("Past answers").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
