import Foundation
import Network

/// A small HTTP/1.1 client that always goes over the Wi-Fi.
///
/// While a Wi-Fi with a login page isn't signed in yet, iOS often keeps apps on mobile data (or
/// on no connection at all) instead of the Wi-Fi, so ordinary requests that must use the Wi-Fi
/// fail at once with "not connected". Pinning the connection to the Wi-Fi itself still reaches
/// the login page, the same way setup apps reach a printer or camera on a Wi-Fi with no internet.
/// Plain http only: login pages that need signing in are found and filled over http.
enum WiFiHTTP {
    struct Response {
        var url: URL
        var status: Int
        var body: Data
    }

    /// Sends the request, following up to 5 redirects like a browser, and keeping the login
    /// page's cookies in `cookies` (many login pages check them).
    static func send(_ request: URLRequest, cookies: CookieJar? = nil, timeout: TimeInterval = 10) async throws -> Response {
        var request = request
        for _ in 0..<6 {
            guard let url = request.url else { throw URLError(.badURL) }
            if let saved = cookies?.cookies(for: url), !saved.isEmpty {
                for (name, value) in HTTPCookie.requestHeaderFields(with: saved) {
                    request.setValue(value, forHTTPHeaderField: name)
                }
            }
            let (status, headers, body) = try await exchange(request, timeout: timeout)
            if let cookies, let setCookie = headers["set-cookie"] {
                cookies.save(HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": setCookie], for: url))
            }
            if [301, 302, 303, 307, 308].contains(status),
               let location = headers["location"],
               let next = URL(string: location, relativeTo: url)?.absoluteURL {
                guard next.scheme?.lowercased() == "http" else { throw URLError(.unsupportedURL) }
                var follow = URLRequest(url: next)
                // Like a browser: 307 and 308 repeat the request, the others turn it into a GET.
                if status == 307 || status == 308 {
                    follow.httpMethod = request.httpMethod
                    follow.httpBody = request.httpBody
                    follow.allHTTPHeaderFields = request.allHTTPHeaderFields
                }
                follow.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
                request = follow
                continue
            }
            return Response(url: url, status: status, body: body)
        }
        throw URLError(.httpTooManyRedirects)
    }

    /// The login page's cookies, kept between requests.
    final class CookieJar: @unchecked Sendable {
        private let lock = NSLock()
        private var cookies: [HTTPCookie] = []

        func save(_ new: [HTTPCookie]) {
            lock.withLock {
                for cookie in new {
                    cookies.removeAll { $0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path }
                    if (cookie.expiresDate ?? .distantFuture) > Date() { cookies.append(cookie) }
                }
            }
        }

        func cookies(for url: URL) -> [HTTPCookie] {
            guard let host = url.host?.lowercased() else { return [] }
            let path = url.path.isEmpty ? "/" : url.path
            return lock.withLock {
                cookies.filter { cookie in
                    let domain = cookie.domain.lowercased()
                    let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
                    let hostMatches = host == bare || host.hasSuffix("." + bare)
                    return hostMatches && path.hasPrefix(cookie.path) && (cookie.expiresDate ?? .distantFuture) > Date()
                }
            }
        }
    }

    #if DEBUG
    /// The end-to-end test runs on a Mac without Wi-Fi: let it use any connection.
    static var requireWiFi: Bool { !UserDefaults.standard.bool(forKey: "testWiFiHTTP") }
    #else
    static let requireWiFi = true
    #endif

    private static func exchange(_ request: URLRequest, timeout: TimeInterval) async throws -> (Int, [String: String], Data) {
        guard let url = request.url, url.scheme?.lowercased() == "http", let host = url.host,
              let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 80)) else {
            throw URLError(.unsupportedURL)
        }
        let parameters = NWParameters.tcp
        if requireWiFi { parameters.requiredInterfaceType = .wifi }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
        let exchange = Exchange(connection: connection, request: Self.encode(request, url: url, host: host))
        return try await withTaskCancellationHandler {
            try await exchange.run(timeout: timeout)
        } onCancel: {
            exchange.finish(.failure(URLError(.cancelled)))
        }
    }

    private static func encode(_ request: URLRequest, url: URL, host: String) -> Data {
        let method = request.httpMethod ?? "GET"
        var target = url.path.isEmpty ? "/" : URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? url.path
        if target.isEmpty { target = "/" }
        if let query = url.query { target += "?" + query }
        let body = request.httpBody ?? Data()
        var headers: [(String, String)] = [
            ("Host", url.port.map { "\(host):\($0)" } ?? host),
            ("Connection", "close"),
            ("Accept", "text/html,application/xhtml+xml,application/json,*/*"),
            ("Accept-Encoding", "identity"),
            ("User-Agent", "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"),
        ]
        let fixed = Set(headers.map { $0.0.lowercased() } + ["content-length"])
        for (name, value) in request.allHTTPHeaderFields ?? [:] where !fixed.contains(name.lowercased()) {
            headers.append((name, value))
        }
        if method != "GET" || !body.isEmpty { headers.append(("Content-Length", String(body.count))) }
        var text = "\(method) \(target) HTTP/1.1\r\n"
        for (name, value) in headers { text += "\(name): \(value)\r\n" }
        text += "\r\n"
        return Data(text.utf8) + body
    }

    /// One request and its answer on one connection.
    private final class Exchange: @unchecked Sendable {
        private let connection: NWConnection
        private let request: Data
        private let queue = DispatchQueue(label: Exchange.queueName)
        private static let queueName = "com.wificonnect.wifihttp"
        private let lock = NSLock()
        private var continuation: CheckedContinuation<(Int, [String: String], Data), Error>?
        private var finished = false
        private var received = Data()

        init(connection: NWConnection, request: Data) {
            self.connection = connection
            self.request = request
        }

        func run(timeout: TimeInterval) async throws -> (Int, [String: String], Data) {
            try await withCheckedThrowingContinuation { continuation in
                // Cancelled before it started: answer straight away.
                let cancelled = lock.withLock {
                    if finished { return true }
                    self.continuation = continuation
                    return false
                }
                if cancelled {
                    continuation.resume(throwing: URLError(.cancelled))
                    return
                }
                connection.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.connection.send(content: self.request, completion: .contentProcessed { error in
                            if let error { self.finish(.failure(error)) } else { self.receive() }
                        })
                    case .waiting(let error), .failed(let error):
                        // Waiting means there's no Wi-Fi to use right now: don't wait for one.
                        self.finish(.failure(error))
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.finish(.failure(URLError(.timedOut)))
                }
            }
        }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data { self.received.append(data) }
                if let response = Self.parse(self.received, complete: isComplete) {
                    self.finish(.success(response))
                } else if let error {
                    self.finish(.failure(error))
                } else if isComplete {
                    self.finish(.failure(URLError(.badServerResponse)))
                } else {
                    self.receive()
                }
            }
        }

        func finish(_ result: Result<(Int, [String: String], Data), Error>) {
            let continuation: CheckedContinuation<(Int, [String: String], Data), Error>? = lock.withLock {
                guard !finished else { return nil }
                finished = true
                defer { self.continuation = nil }
                return self.continuation
            }
            guard let continuation else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            continuation.resume(with: result)
        }

        /// The status, headers and body once the whole answer is in, or nil while more is coming.
        static func parse(_ data: Data, complete: Bool) -> (Int, [String: String], Data)? {
            guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
            let head = String(decoding: data[..<split.lowerBound], as: UTF8.self)
            var lines = head.components(separatedBy: "\r\n")
            let statusLine = lines.removeFirst().split(separator: " ")
            guard statusLine.count >= 2, let status = Int(statusLine[1]) else { return nil }
            var headers: [String: String] = [:]
            for line in lines {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                // Several cookies come as several Set-Cookie lines: keep them all, joined the way
                // HTTPCookie reads them.
                if let earlier = headers[name], name == "set-cookie" {
                    headers[name] = earlier + ", " + value
                } else {
                    headers[name] = value
                }
            }
            let body = Data(data[split.upperBound...])
            if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
                return dechunk(body).map { (status, headers, $0) } ?? (complete ? (status, headers, body) : nil)
            }
            if let length = headers["content-length"].flatMap(Int.init) {
                if body.count >= length { return (status, headers, body.prefix(length)) }
                return complete ? (status, headers, body) : nil
            }
            // No length given: the answer ends when the server closes the connection.
            if status == 204 || status == 304 || (100..<200).contains(status) { return (status, headers, Data()) }
            return complete ? (status, headers, body) : nil
        }

        /// The body of a chunked answer, or nil until its last chunk has arrived.
        static func dechunk(_ data: Data) -> Data? {
            var result = Data()
            var index = data.startIndex
            let crlf = Data("\r\n".utf8)
            while true {
                guard let lineEnd = data.range(of: crlf, in: index..<data.endIndex) else { return nil }
                let sizeText = String(decoding: data[index..<lineEnd.lowerBound], as: UTF8.self)
                    .split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                guard let size = Int(sizeText, radix: 16) else { return nil }
                let start = lineEnd.upperBound
                if size == 0 { return result }
                guard data.distance(from: start, to: data.endIndex) >= size + 2 else { return nil }
                let end = data.index(start, offsetBy: size)
                result.append(data[start..<end])
                index = data.index(end, offsetBy: 2)
            }
        }
    }
}
