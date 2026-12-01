import ActivityKit
import Foundation

/// Starts and ends the online timer on the Lock Screen and in the Dynamic Island.
@MainActor
enum LiveOnline {
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.liveTimer) as? Bool ?? true
    }

    /// Shows the timer counting from `since`, or moves an existing one to it.
    static func start(since: Date) {
        guard isEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = OnlineActivityAttributes.ContentState(since: since)
        if let current = Activity<OnlineActivityAttributes>.activities.first {
            guard current.content.state != state else { return }
            Task { await current.update(ActivityContent(state: state, staleDate: nil)) }
            return
        }
        let network = UserDefaults.standard.string(forKey: SettingsKey.wifiName) ?? SettingsKey.defaultWifiName
        _ = try? Activity.request(
            attributes: OnlineActivityAttributes(network: network.isEmpty ? SettingsKey.defaultWifiName : network),
            content: ActivityContent(state: state, staleDate: nil)
        )
    }

    /// Takes the timer away: signed out, or off the Wi-Fi.
    static func end() {
        for activity in Activity<OnlineActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
