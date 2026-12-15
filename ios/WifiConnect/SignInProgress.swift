import Foundation
import Observation

/// Where a sign-in from the app has got to, for TapIn's step-by-step feedback
/// ("Found the login page", "Signing in", "Checking the internet").
@MainActor
@Observable
final class SignInProgress {
    enum Step: Int, Comparable {
        case finding = 1, signingIn, checking

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    static let shared = SignInProgress()

    /// The step in progress; nil when not signing in.
    var step: Step?
    /// The login page's address, once found (e.g. 203.0.144.1).
    var portal: String?

    nonisolated static func report(_ step: Step, portal: String? = nil) {
        Task { @MainActor in
            shared.step = step
            if let portal { shared.portal = portal }
        }
    }

    func reset() {
        step = nil
        portal = nil
    }
}
