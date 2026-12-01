import BackgroundTasks
import Foundation

/// Stay signed in: in the background, check now and then whether the campus Wi-Fi has
/// logged you out, and sign back in. iOS decides exactly when this runs.
enum KeepAlive {
    static let identifier = "com.wificonnect.keepalive"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.staySignedIn) as? Bool ?? true
    }

    /// Tell you when you've been logged out (instead of, or when, signing back in doesn't work).
    static var alertsEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.alertWhenLoggedOut) as? Bool ?? true
    }

    static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard isEnabled || alertsEnabled, Credentials.isConfigured else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func run() async {
        schedule()
        guard isEnabled || alertsEnabled, Credentials.isConfigured else { return }
        // You signed out on purpose: wait until you sign in again.
        guard !UserDefaults.standard.bool(forKey: SettingsKey.signedOutByUser) else { return }
        let status = await WifiStatus.check()
        if status == .offline {
            await MainActor.run { LiveOnline.end() }
        }
        guard status == .loginNeeded else { return }
        if isEnabled, (try? await SignIn.run(.background)) == .loggedIn {
            await Notifier.signedIn()
        } else if alertsEnabled {
            await MainActor.run { LiveOnline.end() }
            await Notifier.loggedOut()
        }
    }
}
