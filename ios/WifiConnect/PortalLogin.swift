import Foundation
import Network

enum LoginOutcome {
    case alreadyOnline
    case loggedIn
}

enum LoginError: LocalizedError {
    case missingCredentials
    /// With what went wrong underneath, for the diagnostics.
    case notOnWiFi(String? = nil)
    case formNotFound
    case invalidURL
    case network(String)
    case stillOffline
    case noSignOutLink
    case stillSignedIn
    /// An automatic sign-in skipped a login page that doesn't look like the school's.
    case notSchoolPortal
    /// The login page answered, but said no (e.g. a wrong password), in its own words.
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return String(localized: "Add your student ID and password in Settings first.")
        case .notOnWiFi(let detail):
            // On a Wi-Fi with a login page, iPhone keeps apps off it while its own login page handles it.
            let text = String(localized: "Couldn't reach the Wi-Fi. If you're on the school Wi-Fi, iPhone may be keeping apps off it until you sign in: turn off Auto-Login for it in Settings › Wi-Fi › ⓘ, or tap Open Login Page.")
            return detail.map { "\(text) (\($0))" } ?? text
        case .formNotFound:
            return String(localized: "Couldn't find a login form on your school's page. Set the login page manually in Settings.")
        case .invalidURL:
            return String(localized: "The custom login URL in Settings isn't valid.")
        case .network(let message):
            return String(localized: "The login page didn't respond: \(message)")
        case .stillOffline:
            return String(localized: "Signed in, but there's still no internet. Check your student ID and password.")
        case .noSignOutLink:
            return String(localized: "Your school's login page didn't show a sign-out link. You can add one in Settings › Login Page.")
        case .stillSignedIn:
            return String(localized: "The sign-out link didn't sign you out.")
        case .notSchoolPortal:
            return String(localized: "This Wi-Fi's login page doesn't look like your school's, so the app didn't sign in by itself. Tap the circle to sign in anyway.")
        case .rejected(let message):
            return String(localized: "The login page said: \(message)")
        }
    }
}

/// Detects the campus captive portal and signs in to it.
struct PortalLogin {
    struct Page {
        var url: URL
        var html: String
    }

    enum ProbeResult {
        case online
        case portal(Page)
    }

    /// The page iOS itself uses to detect Wi-Fi login screens.
    static var probeURL: URL {
        #if DEBUG
        // Lets the end-to-end test point the app at a mock login page.
        if let override = UserDefaults.standard.string(forKey: "testProbeURL"), let url = URL(string: override) {
            return url
        }
        #endif
        return URL(string: "http://captive.apple.com/hotspot-detect.html")!
    }

    private let session: URLSession

    init() {
        session = Self.sharedSession
    }

    /// One session for the app's lifetime, so the login page's cookies are still there when
    /// signing out (and sessions aren't leaked).
    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 25
        config.allowsCellularAccess = false // Always talk over Wi-Fi, never mobile data.
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        ]
        return URLSession(configuration: config, delegate: PortalTrust(), delegateQueue: nil)
    }()

    func logIn(
        studentID: String,
        password: String,
        settings: PortalSettings,
        trace: LoginTrace? = nil,
        allowPortal: ((URL) -> Bool)? = nil,
        waitForWiFi: Bool = false
    ) async throws -> LoginOutcome {
        guard !studentID.isEmpty, !password.isEmpty else { throw LoginError.missingCredentials }

        SignInProgress.report(.finding)
        let result = try await probeWhenWiFiIsReady(waiting: waitForWiFi)
        guard case .portal(let page) = result else { return .alreadyOnline }
        trace?.portalURL = page.url
        if let allowPortal, !allowPortal(page.url) { throw LoginError.notSchoolPortal }
        SignInProgress.report(.signingIn, portal: page.url.host)

        if !settings.useCustomPortal, SangforPortal.isSangfor(page.url) {
            try await sangforLogIn(portal: page.url, studentID: studentID, password: password, trace: trace)
            SignInProgress.report(.checking, portal: page.url.host)
            for attempt in 0..<4 {
                if attempt > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
                if case .online? = try? await probe() { return .loggedIn }
            }
            throw LoginError.stillOffline
        }

        let submission: FormSubmission
        if settings.useCustomPortal {
            // A path like "/login" is resolved against this building's login page, so one
            // setting works across blocks whose portals live at different addresses.
            let urlString = settings.loginURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !urlString.isEmpty,
                  let url = URL(string: urlString, relativeTo: page.url)?.absoluteURL,
                  url.scheme != nil, url.host != nil else {
                throw LoginError.invalidURL
            }
            let extra = settings.parsedExtraFields
            let overridden = Set(extra.map(\.name) + [settings.usernameField, settings.passwordField])
            // Hidden one-time tokens change every visit, so take fresh ones from the page when it has a form.
            var fields = (HTMLForm.loginForm(in: page.html, baseURL: page.url)?.inputs ?? [])
                .filter { $0.type == "hidden" && !overridden.contains($0.name) }
                .map { FormField(name: $0.name, value: $0.value) }
            fields += extra
            fields.append(FormField(name: settings.usernameField, value: studentID))
            fields.append(FormField(name: settings.passwordField, value: password))
            submission = FormSubmission(url: url, method: settings.method, fields: fields)
        } else {
            guard let form = HTMLForm.loginForm(in: page.html, baseURL: page.url),
                  let filled = form.submission(username: studentID, password: password) else {
                throw LoginError.formNotFound
            }
            submission = filled
        }

        trace?.formAction = submission.url
        trace?.method = submission.method
        trace?.fieldNames = submission.fields.map(\.name)

        // The page after signing in is often slow or cut off as the network lets you through,
        // so a failure there isn't the final word: check whether you're online either way.
        var landing: Page?
        var submitError: Error?
        do {
            landing = try await submit(submission, referer: page.url)
        } catch {
            submitError = error
        }
        rememberSignOutLink(landing: landing, portal: page.url)
        SignInProgress.report(.checking, portal: page.url.host)

        // Give the network a moment to let us through, then confirm.
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            if case .online? = try? await probe() { return .loggedIn }
        }
        throw submitError ?? LoginError.stillOffline
    }

    /// The Shortcuts automation runs the moment the iPhone joins the Wi-Fi, often before the
    /// connection can carry anything: keep trying for a few seconds before giving up.
    /// (Only for sign-ins you didn't start yourself: a tap with no Wi-Fi says so straight away.)
    private func probeWhenWiFiIsReady(waiting: Bool) async throws -> ProbeResult {
        var lastError: Error?
        // About 20 seconds: joining a busy campus Wi-Fi can take a while.
        for attempt in 0..<(waiting ? 14 : 1) {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            if Task.isCancelled { break }
            do {
                return try await probe()
            } catch {
                lastError = error
            }
        }
        throw LoginError.notOnWiFi(lastError.map(Self.describe))
    }

    /// A short technical description of a connection error, e.g. "URLError -1009", for the diagnostics.
    static func describe(_ error: Error) -> String {
        if let error = error as? ReachError { return error.detail }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        if let error = error as? NWError { return "Wi-Fi: \(error.debugDescription)" }
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    /// Neither the usual way nor pinned to the Wi-Fi reached the page.
    struct ReachError: Error {
        var detail: String
    }

    /// Cookies for requests pinned to the Wi-Fi, kept for the app's lifetime like the session's.
    private static let wifiCookies = WiFiHTTP.CookieJar()

    /// Errors that mean the request never got onto the Wi-Fi.
    private static let notReached: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
        .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
    ]

    /// Loads a page. If iOS won't put the request on the Wi-Fi (as it does while the Wi-Fi's login
    /// page isn't signed in yet), asks again over a connection pinned to the Wi-Fi.
    private func load(_ request: URLRequest) async throws -> (data: Data, url: URL, status: Int) {
        let url = request.url!
        let plain = url.scheme?.lowercased() == "http"
        #if DEBUG
        // The end-to-end test uses the pinned connection for everything, to check it works.
        if plain, UserDefaults.standard.bool(forKey: "testWiFiHTTP") {
            let response = try await WiFiHTTP.send(request, cookies: Self.wifiCookies)
            return (response.body, response.url, response.status)
        }
        #endif
        do {
            let (data, response) = try await session.data(for: request)
            return (data, response.url ?? url, (response as? HTTPURLResponse)?.statusCode ?? 200)
        } catch let first as URLError where plain && Self.notReached.contains(first.code) {
            do {
                let response = try await WiFiHTTP.send(request, cookies: Self.wifiCookies)
                return (response.body, response.url, response.status)
            } catch {
                throw ReachError(detail: "URLError \(first.code.rawValue); \(Self.describe(error))")
            }
        }
    }

    /// Signs in to a Sangfor login page with its background request. Tries the scrambled password
    /// first (newer controllers), then the plain one (older controllers).
    private func sangforLogIn(portal: URL, studentID: String, password: String, trace: LoginTrace?) async throws {
        guard let url = SangforPortal.loginURL(for: portal) else { throw LoginError.formNotFound }
        var said: String?
        for scrambled in [true, false] {
            let fields = SangforPortal.signInFields(studentID: studentID, password: password, scrambled: scrambled)
            trace?.formAction = url
            trace?.method = "POST"
            trace?.fieldNames = fields.map(\.name)
            let page = try await submit(FormSubmission(url: url, method: "POST", fields: fields), referer: portal)
            let answer = SangforPortal.answer(page?.html ?? "")
            if answer.success {
                let defaults = UserDefaults.standard
                defaults.set(portal.absoluteString, forKey: SettingsKey.lastPortalURL)
                defaults.set(url.absoluteString, forKey: SettingsKey.detectedSignOutURL)
                return
            }
            said = answer.message ?? said
        }
        throw said.map(LoginError.rejected) ?? LoginError.stillOffline
    }

    /// Finds the login form on the current network, for filling in the manual settings.
    func detectForm() async throws -> HTMLForm? {
        let result: ProbeResult
        do {
            result = try await probe()
        } catch {
            throw LoginError.notOnWiFi(Self.describe(error))
        }
        guard case .portal(let page) = result else { return nil }
        guard let form = HTMLForm.loginForm(in: page.html, baseURL: page.url) else {
            throw LoginError.formNotFound
        }
        return form
    }

    func probe() async throws -> ProbeResult {
        var page = try await fetch(Self.probeURL)
        if page.url.host == Self.probeURL.host,
           page.html.range(of: "<body>success</body>", options: .caseInsensitive) != nil {
            return .online
        }
        // Some portals bounce through a page or two of meta/JavaScript redirects.
        for _ in 0..<3 {
            guard HTMLForm.loginForm(in: page.html, baseURL: page.url) == nil,
                  let next = HTMLForm.clientRedirect(in: page.html, baseURL: page.url) else { break }
            page = try await fetch(next)
        }
        return .portal(page)
    }

    private func fetch(_ url: URL) async throws -> Page {
        let (data, finalURL, _) = try await load(URLRequest(url: url))
        let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return Page(url: finalURL, html: html)
    }

    /// Signs out using the link found after signing in, or the one set in Settings.
    func signOut() async throws {
        let defaults = UserDefaults.standard
        let base = defaults.string(forKey: SettingsKey.lastPortalURL).flatMap(URL.init(string:))
        let custom = (defaults.string(forKey: SettingsKey.signOutURL) ?? "").trimmingCharacters(in: .whitespaces)
        let url = custom.isEmpty
            ? defaults.string(forKey: SettingsKey.detectedSignOutURL).flatMap(URL.init(string:))
            : URL(string: custom, relativeTo: base)?.absoluteURL
        guard let url, url.host != nil else { throw LoginError.noSignOutLink }

        do {
            if SangforPortal.isSangfor(url) {
                // Sangfor signs out with a background request, like signing in.
                _ = try await submit(FormSubmission(url: url, method: "POST", fields: SangforPortal.signOutFields), referer: url)
            } else {
                let (_, _, status) = try await load(URLRequest(url: url))
                // Some sign-out links are forms that only accept POST.
                if status == 405 {
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    _ = try await load(request)
                }
            }
        } catch {
            throw LoginError.network(error.localizedDescription)
        }
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            if case .portal? = try? await probe() { return }
        }
        throw LoginError.stillSignedIn
    }

    private func rememberSignOutLink(landing: Page?, portal: URL) {
        let defaults = UserDefaults.standard
        defaults.set(portal.absoluteString, forKey: SettingsKey.lastPortalURL)
        if let landing, let link = HTMLForm.signOutLink(in: landing.html, baseURL: landing.url) {
            defaults.set(link.absoluteString, forKey: SettingsKey.detectedSignOutURL)
        } else {
            // Don't keep a link from another building's login page.
            defaults.removeObject(forKey: SettingsKey.detectedSignOutURL)
        }
    }

    /// Sends the form and returns the page it led to, if any.
    private func submit(_ submission: FormSubmission, referer: URL) async throws -> Page? {
        let body = submission.fields
            .map { "\(Self.formEncode($0.name))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")

        var request: URLRequest
        if submission.method.uppercased() == "GET" {
            // Like a browser, the form's fields replace the action's own query.
            var components = URLComponents(url: submission.url, resolvingAgainstBaseURL: false)
            components?.percentEncodedQuery = body
            request = URLRequest(url: components?.url ?? submission.url)
        } else {
            request = URLRequest(url: submission.url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        }
        request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")

        do {
            let (data, finalURL, _) = try await load(request)
            let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            return Page(url: finalURL, html: html)
        } catch {
            throw LoginError.network(error.localizedDescription)
        }
    }

    private static let formAllowed = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*"
    )

    private static func formEncode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? s
    }
}

/// Campus login pages in each building often sit on a bare private IP address with a certificate
/// that can't match it. Accept those, and only those: other sites are checked as usual.
final class PortalTrust: NSObject, URLSessionDelegate {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              Self.isPrivateAddress(challenge.protectionSpace.host) else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }

    /// 10.0.0.0/8, 172.16.0.0/12 and 192.168.0.0/16.
    static func isPrivateAddress(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        switch (parts[0], parts[1]) {
        case (10, _): return true
        case (172, 16...31): return true
        case (192, 168): return true
        default: return false
        }
    }
}
