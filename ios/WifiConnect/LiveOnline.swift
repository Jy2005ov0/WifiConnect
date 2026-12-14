import ActivityKit
import Foundation

/// Earlier versions showed an online timer on the Lock Screen and in the Dynamic Island.
/// It's gone now: take away any still showing from before the update.
enum LiveOnline {
    static func removeLeftovers() async {
        for activity in Activity<OnlineActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
