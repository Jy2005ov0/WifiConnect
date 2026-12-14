import ActivityKit
import Foundation

/// The online timer earlier versions showed on the Lock Screen and in the Dynamic Island.
/// Kept only so the app can take away one still showing from before the update.
struct OnlineActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When you were signed in.
        var since: Date
    }

    /// The Wi-Fi's name, e.g. utarwifi.
    var network: String
}
