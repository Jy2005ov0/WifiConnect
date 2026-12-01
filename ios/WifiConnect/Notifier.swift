import Foundation
import UserNotifications

/// "Connected to utarwifi" notifications when the app signs in on its own.
enum Notifier {
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.notifyOnConnect) as? Bool ?? true
    }

    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// `delay` lets the README screenshots catch the banner on the Home Screen.
    static func signedIn(delay: TimeInterval = 0) async {
        guard isEnabled else { return }
        let network = UserDefaults.standard.string(forKey: SettingsKey.wifiName) ?? SettingsKey.defaultWifiName
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Connected to \(network)")
        content.body = String(localized: "You're signed in and online.")
        content.threadIdentifier = "sign-in"
        // Reusing the identifier replaces the previous notification instead of stacking them.
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        let request = UNNotificationRequest(identifier: "sign-in", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// "Logged out of utarwifi": the campus Wi-Fi signed you out and the app didn't sign you back in.
    /// Shown at most once an hour. Tapping it opens the app and signs in.
    static func loggedOut() async {
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: SettingsKey.loggedOutAlertAt)
        guard Date().timeIntervalSince1970 - last > 60 * 60 else { return }
        defaults.set(Date().timeIntervalSince1970, forKey: SettingsKey.loggedOutAlertAt)
        let network = defaults.string(forKey: SettingsKey.wifiName) ?? SettingsKey.defaultWifiName
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Logged out of \(network)")
        content.body = String(localized: "The campus Wi-Fi signed you out. Tap to sign in again.")
        content.sound = .default
        content.threadIdentifier = "sign-in"
        let request = UNNotificationRequest(identifier: loggedOutID, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static let loggedOutID = "logged-out"
}

/// Opens the app and signs in when you tap "Logged out", and shows banners while the app is open.
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationHandler()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == Notifier.loggedOutID else { return }
        await MainActor.run {
            ConnectRequest.pending = true
            NotificationCenter.default.post(name: .connectRequested, object: nil)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// "Time to change your password?": a reminder every few months, if you turn it on.
enum PasswordReminder {
    private static let id = "password-reminder"

    /// The password was just changed in the app: count from now.
    static func passwordChanged() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: SettingsKey.passwordChangedAt)
        schedule()
    }

    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let defaults = UserDefaults.standard
        let days = defaults.integer(forKey: SettingsKey.passwordReminderDays)
        guard days > 0 else { return }
        if defaults.object(forKey: SettingsKey.passwordChangedAt) == nil {
            defaults.set(Date().timeIntervalSince1970, forKey: SettingsKey.passwordChangedAt)
        }
        let changed = Date(timeIntervalSince1970: defaults.double(forKey: SettingsKey.passwordChangedAt))
        // Overdue already: remind tomorrow instead of straight away.
        let due = max(changed.addingTimeInterval(Double(days) * 24 * 60 * 60), Date().addingTimeInterval(24 * 60 * 60))
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Time to change your password?")
        content.body = String(localized: "It's been \(days) days. After you change it, update it in WiFi Connect too, so signing in keeps working.")
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: due.timeIntervalSinceNow, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
