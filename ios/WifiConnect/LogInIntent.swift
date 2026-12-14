import AppIntents
import UIKit

/// Lets Shortcuts (and Siri) sign in without opening the app,
/// e.g. from an automation that runs when you join the school Wi-Fi.
struct LogInIntent: AppIntent, ForegroundContinuableIntent {
    static var title: LocalizedStringResource = "Log In to Campus Wi-Fi"
    static var description = IntentDescription("Signs in to your school's Wi-Fi login page with your saved student ID and password.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome: LoginOutcome
        do {
            outcome = try await SignIn.run(.shortcut)
        } catch LoginError.notOnWiFi(_) {
            // iPhone keeps apps off a Wi-Fi whose login page isn't signed in yet, but Safari can
            // still open the page, with the saved password filled in: offer that instead.
            throw needsToContinueInForegroundError("iPhone isn't letting apps use this Wi-Fi yet. Open the login page to sign in?") {
                let saved = UserDefaults.standard.string(forKey: SettingsKey.lastPortalURL).flatMap(URL.init(string:))
                _ = await UIApplication.shared.open(saved ?? URL(string: "http://captive.apple.com/")!)
            }
        }
        switch outcome {
        case .alreadyOnline:
            return .result(dialog: "You're already online.")
        case .loggedIn:
            // A Shortcuts automation runs this when you arrive, so say so.
            await Notifier.signedIn()
            return .result(dialog: "Logged in to campus Wi-Fi.")
        }
    }
}

/// Takes the online timer off the Lock Screen and Dynamic Island: for a Shortcuts automation
/// that runs when you leave the school Wi-Fi, even with the app closed.
struct StopOnlineTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Online Timer"
    static var description = IntentDescription("Takes the online timer off the Lock Screen and Dynamic Island. Use it in an automation for when you leave the school Wi-Fi.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await LiveOnline.endNow()
        return .result()
    }
}

struct WifiConnectShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogInIntent(),
            phrases: [
                "Log in with \(.applicationName)",
                "Connect to campus Wi-Fi with \(.applicationName)",
            ],
            shortTitle: "Log In",
            systemImageName: "wifi"
        )
        AppShortcut(
            intent: StopOnlineTimerIntent(),
            phrases: ["Stop the online timer in \(.applicationName)"],
            shortTitle: "Stop Online Timer",
            systemImageName: "timer"
        )
    }
}
