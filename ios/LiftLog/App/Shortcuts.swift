import AppIntents
import Foundation

/// Siri asks "What did you do?", you answer, and Lift Log logs it in the background and Siri says the reply.
/// Works with the phone locked in a pocket; nothing opens on screen.
struct TellLiftLogIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a set"
    static let description = IntentDescription("Log a set or cardio, or ask what you did last time, by voice.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "What did you do?", requestValueDialog: "What did you do?")
    var request: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let a = AppModel.shared.assistant
        await a.send(request, quiet: true)   // Siri says the answer itself
        let r = a.reply
        let said = [r?.text ?? "", r?.win ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        let line = Speaker.speakable(said.isEmpty ? "Sorry, I didn't catch that." : said)
        return .result(dialog: "\(line)")
    }
}

struct LiftLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TellLiftLogIntent(),
                    phrases: ["Log a set in \(.applicationName)", "Tell \(.applicationName)", "Ask \(.applicationName)"],
                    shortTitle: "Log a set", systemImageName: "mic.fill")
    }
}
