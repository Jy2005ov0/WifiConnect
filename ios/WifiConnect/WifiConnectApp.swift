import SwiftUI
import UserNotifications

@main
struct WifiConnectApp: App {
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .system
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue
    @Environment(\.scenePhase) private var scenePhase

    init() {
        NavigationBarStyle.applyAndFollowTextSize()
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
        Task { await LiveOnline.removeLeftovers() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                // TapIn (the Lecture 3 layout) or WiFi Connect, chosen when the app is built.
                if AppVariant.isTapIn {
                    TapInRootView()
                } else {
                    ContentView()
                }
            }
                .tint(accent.color)
                .onAppear { appearance.apply() }
                .onChange(of: appearance) { appearance.apply(animated: true) }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { KeepAlive.schedule() }
        }
        .backgroundTask(.appRefresh(KeepAlive.identifier)) {
            await KeepAlive.run()
        }
    }
}
