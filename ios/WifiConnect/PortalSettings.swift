import Foundation

enum SettingsKey {
    static let wifiName = "wifiName"
    static let useCustomPortal = "useCustomPortal"
    static let loginURL = "loginURL"
    static let method = "method"
    static let usernameField = "usernameField"
    static let passwordField = "passwordField"
    static let extraFields = "extraFields"
    static let staySignedIn = "staySignedIn"
    static let notifyOnConnect = "notifyOnConnect"
    static let requireUnlock = "requireUnlock"
    static let signOutURL = "signOutURL"
    /// Learned while signing in: the sign-out link and the login page it came from.
    static let detectedSignOutURL = "detectedSignOutURL"
    static let lastPortalURL = "lastPortalURL"
    /// Set when you sign out yourself, so Stay Signed In doesn't sign you straight back in.
    static let signedOutByUser = "signedOutByUser"
    /// Whether the welcome page (the clock you swipe up) shows when the app opens. On by default.
    static let showWelcome = "showWelcome"

    /// Show the online timer on the Lock Screen and in the Dynamic Island. On by default.
    static let liveTimer = "liveTimer"
    /// Tell you when the campus Wi-Fi has logged you out. On by default.
    static let alertWhenLoggedOut = "alertWhenLoggedOut"
    /// Remind you to change your password every this many days (0: never).
    static let passwordReminderDays = "passwordReminderDays"
    /// When the password was last changed in the app (seconds since 1970).
    static let passwordChangedAt = "passwordChangedAt"
    /// When the last "logged out" alert was shown, so it isn't repeated every check.
    static let loggedOutAlertAt = "loggedOutAlertAt"

    /// UTAR's campus Wi-Fi.
    static let defaultWifiName = "utarwifi"
}

/// How to reach the school's login page. By default the page is detected automatically.
struct PortalSettings {
    var useCustomPortal = false
    var loginURL = ""
    var method = "POST"
    var usernameField = "username"
    var passwordField = "password"
    /// Extra `name=value` pairs, one per line.
    var extraFields = ""

    static func load(from defaults: UserDefaults = .standard) -> PortalSettings {
        var s = PortalSettings()
        s.useCustomPortal = defaults.bool(forKey: SettingsKey.useCustomPortal)
        s.loginURL = defaults.string(forKey: SettingsKey.loginURL) ?? s.loginURL
        s.method = defaults.string(forKey: SettingsKey.method) ?? s.method
        s.usernameField = defaults.string(forKey: SettingsKey.usernameField) ?? s.usernameField
        s.passwordField = defaults.string(forKey: SettingsKey.passwordField) ?? s.passwordField
        s.extraFields = defaults.string(forKey: SettingsKey.extraFields) ?? s.extraFields
        return s
    }

    var parsedExtraFields: [FormField] {
        extraFields
            .split(whereSeparator: { $0 == "\n" || $0 == "&" })
            .compactMap { line in
                let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let name = parts[0].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return nil }
                let value = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                return FormField(name: name, value: value)
            }
    }
}
