import ActivityKit
import Foundation
import Network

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
        Task { await endNow() }
    }

    /// Takes the timer away and waits until it has gone (for Shortcuts, which may stop the app soon after).
    static func endNow() async {
        for activity in Activity<OnlineActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static let monitor = NWPathMonitor(requiredInterfaceType: .wifi)

    /// While the app is running, even in the background: when the Wi-Fi goes (you've left the
    /// campus), take the timer away straight away.
    static func watchWiFi() {
        monitor.pathUpdateHandler = { path in
            guard path.status == .unsatisfied else { return }
            Task { @MainActor in
                guard !Activity<OnlineActivityAttributes>.activities.isEmpty else { return }
                await endNow()
            }
        }
        monitor.start(queue: DispatchQueue(label: queueName))
    }

    private static let queueName = "com.wificonnect.wifiwatch"
}
