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
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            if voice.isListening {
                // Live words while speaking, big enough to read at arm's length.
                VStack(alignment: .leading, spacing: 6) {
                    Label("Listening…", systemImage: "waveform").font(.footnote.weight(.semibold)).foregroundStyle(.green)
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
            } else if let r = assistant.reply { ReplyCard(reply: r, showRecent: $showRecent) }
            HStack(spacing: 12) {
                Button {
                    Task { voice.hints = store.knownNames; await voice.toggle { text in Task { await assistant.send(text) } } }
                } label: {
                    ZStack {
                        Circle().fill(voice.isListening ? Color.blue : Color.green)
                            .scaleEffect(voice.isListening ? 1 + CGFloat(voice.level) * 0.25 : 1)
                            .animation(.easeOut(duration: 0.1), value: voice.level)
                        Image(systemName: voice.isListening ? "arrow.up" : "mic.fill").font(.title2.weight(.semibold)).foregroundStyle(.white)
                    }
                    .frame(width: 56, height: 56)
                }
                .accessibilityLabel(voice.isListening ? "Send" : "Talk")
                .disabled(assistant.busy)

                if typing {
                    TextField("Log a set or ask", text: $typed)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { let t = typed; typed = ""; typing = false; Task { await assistant.send(t) } }
                        .padding(.horizontal, 14).frame(height: 48)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                } else {
                    Button { if !voice.isListening { typing = true; focused = true } } label: {
                        Text(prompt).font(.body).foregroundStyle(voice.isListening ? .primary : .secondary)
                            .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    // While listening this throws the recording away; otherwise it switches to typing.
                    if voice.isListening { voice.stop(send: false) } else { typing.toggle(); focused = typing }
                } label: {
                    Image(systemName: typing || voice.isListening ? "xmark" : "keyboard").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel(voice.isListening ? "Cancel, don't send" : typing ? "Close keyboard" : "Type instead")
            }
            if voice.state == .denied {
                Text("Turn on Microphone and Speech Recognition for Lift Log in Settings, or tap the keyboard to type.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
        .background(.bar)
        .sheet(isPresented: $showRecent) { RecentView() }
        .onChange(of: assistant.draft) { _, d in
            guard let d else { return }
            typed = d; typing = true; focused = true; assistant.draft = nil
        }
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
            if !reply.heard.isEmpty { Text("“\(reply.heard)”").font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            if reply.thinking { ProgressView().frame(maxWidth: .infinity, alignment: .leading) }
            else { Text(reply.text).font(.body).fixedSize(horizontal: false, vertical: true) }
            if !reply.win.isEmpty {
                Text(reply.win).font(.body.weight(.bold)).foregroundStyle(.green).fixedSize(horizontal: false, vertical: true)
            }
            if reply.upsell {
                Text("You've used today's \(ProStore.freeAITurnsPerDay) free smart messages, so I used simple mode. Pro makes it unlimited.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !reply.thinking {
                HStack(spacing: 18) {
                    if !reply.ops.isEmpty { Button("Undo") { assistant.undoReply() } }
                    if reply.upsell { Button("Unlock Pro") { pro.showPaywall = true } }
                    Button("Recent") { showRecent = true }
                    Spacer()
                    Button { assistant.dismiss() } label: { Image(systemName: "xmark").foregroundStyle(.secondary) }.accessibilityLabel("Close")
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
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
            .navigationTitle("Recent").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
