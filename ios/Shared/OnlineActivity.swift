import ActivityKit
import Foundation

/// The live "Connected · 1:12:05" timer on the Lock Screen and in the Dynamic Island.
struct OnlineActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When you were signed in.
        var since: Date
    }

    /// The Wi-Fi's name, e.g. utarwifi.
    var network: String
}
