import Foundation
import Observation

/// A full connection test over the Wi-Fi, like a speed test app: ping and jitter,
/// then download and upload, each over several parallel connections for a few seconds.
@MainActor
@Observable
final class SpeedTest {
    enum Phase: Equatable {
        case idle, ping, download, upload, done
        case failed(String)
    }

    var phase: Phase = .idle
    /// The speed right now, for the gauge (Mbps).
    var liveMbps: Double = 0
    /// How far through the current stage (0…1).
    var progress: Double = 0
    var ping: Double?
    var jitter: Double?
    var download: Double?
    var upload: Double?
    /// The finished test just saved to the speed history, to name where you were.
    var lastRecordID: UUID?

    var isRunning: Bool {
        switch phase {
        case .ping, .download, .upload: return true
        default: return false
        }
    }

    /// A short line for the main screen, e.g. "↓ 92 · ↑ 41 Mbps".
    var summary: String? {
        guard phase == .done, let download, let upload else { return nil }
        return "↓ \(Self.format(download)) · ↑ \(Self.format(upload)) Mbps"
    }

    static func format(_ mbps: Double) -> String {
        mbps >= 10 ? String(format: "%.0f", mbps) : String(format: "%.1f", mbps)
    }

    nonisolated private static let server = "https://speed.cloudflare.com"
    private static let stageSeconds = 8.0
    private static let streams = 4
    @ObservationIgnored private var task: Task<Void, Never>?

    func start() {
        task?.cancel()
        ping = nil; jitter = nil; download = nil; upload = nil
        liveMbps = 0; progress = 0
        lastRecordID = nil
        task = Task { await run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        if isRunning { phase = .idle }
        liveMbps = 0
    }

    private func run() async {
        do {
            phase = .ping
            try await measurePing()
            phase = .download
            download = try await measureTransfer(upload: false)
            phase = .upload
            upload = try await measureTransfer(upload: true)
            liveMbps = 0
            let record = SpeedRecord(date: .now, download: download ?? 0, upload: upload ?? 0, ping: ping ?? 0)
            SpeedHistory.add(record)
            lastRecordID = record.id
            phase = .done
        } catch {
            // Stopping cancels the requests too, which isn't a failure.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
            liveMbps = 0
            phase = .failed(error is NoDataError
                ? String(localized: "No test data came through. This network may block or hold back speed tests, so try again later or on another Wi-Fi.")
                : String(localized: "Couldn't reach the test server. Make sure you're connected to the Wi-Fi and online."))
        }
    }

    private static func session(delegate: URLSessionDelegate? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = false // Measure the Wi-Fi, not mobile data.
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpMaximumConnectionsPerHost = streams
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    /// Ten small requests on one connection: the median is the ping, the average change is the jitter.
    private func measurePing() async throws {
        let session = Self.session()
        defer { session.invalidateAndCancel() }
        let url = URL(string: "\(Self.server)/__down?bytes=0")!
        _ = try await session.data(from: url) // Sets up the connection.
        var samples: [Double] = []
        for i in 0..<10 {
            try Task.checkCancellation()
            let start = Date()
            _ = try await session.data(from: url)
            samples.append(Date().timeIntervalSince(start) * 1000)
            progress = Double(i + 1) / 10
            ping = samples.sorted()[samples.count / 2]
        }
        let changes = zip(samples, samples.dropFirst()).map { abs($0 - $1) }
        jitter = changes.isEmpty ? 0 : changes.reduce(0, +) / Double(changes.count)
    }

    /// Runs parallel transfers for a few seconds, updating the gauge, and returns the average Mbps.
    private func measureTransfer(upload: Bool) async throws -> Double {
        let counter = TransferCounter()
        let session = Self.session(delegate: counter)
        defer {
            counter.stop()
            session.invalidateAndCancel()
        }
        counter.onTaskFinished = { [weak counter] task, error in
            // Keep the pipes full until the stage ends (checked under the lock, so never after stop()).
            // After a piece arrives, ask for a bigger one. After a failure (a busy server answering
            // "too many requests", a timeout while the network checks a download), wait a moment and
            // ask for a smaller one, rather than letting the stream stop: four stopped streams made the
            // gauge fall to 0 halfway through.
            let last = Int(task.taskDescription ?? "") ?? Self.firstChunk
            if error == nil {
                let size = min(last * 2, Self.largestChunk)
                counter?.ifRunning { Self.startStream(session, upload: upload, size: size) }
            } else {
                let size = max(last / 2, Self.smallestChunk)
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                    counter?.ifRunning { Self.startStream(session, upload: upload, size: size) }
                }
            }
        }
        for _ in 0..<Self.streams { Self.startStream(session, upload: upload, size: Self.firstChunk) }

        liveMbps = 0
        progress = 0
        let start = Date()
        var last = (time: start, bytes: Int64(0))
        // The gauge shows the speed over the last couple of seconds, so a short pause between
        // pieces doesn't drop it to 0 and back.
        var recent = [last]
        // The first second ramps up, so the average counts from then.
        var warm: (time: Date, bytes: Int64)?
        while true {
            try await Task.sleep(nanoseconds: 250_000_000)
            let now = Date()
            let bytes = counter.total
            let elapsed = now.timeIntervalSince(start)
            last = (now, bytes)
            recent.append(last)
            // Keep just enough to cover the window.
            while recent.count > 2, now.timeIntervalSince(recent[1].time) >= Self.gaugeWindow { recent.removeFirst() }
            if let oldest = recent.first, now > oldest.time {
                liveMbps = Double(bytes - oldest.bytes) * 8 / now.timeIntervalSince(oldest.time) / 1_000_000
            }
            progress = min(elapsed / Self.stageSeconds, 1)
            if warm == nil, elapsed >= 1 { warm = (now, bytes) }
            // Every attempt failing and nothing arriving means the server can't be reached.
            if bytes == 0, counter.failures >= Self.streams * 2 { throw URLError(.cannotConnectToHost) }
            if elapsed >= Self.stageSeconds { break }
        }
        // Nothing at all came through: say so, rather than show 0.
        if counter.total == 0 { throw NoDataError() }
        guard let warm, last.time > warm.time else { return liveMbps }
        return Double(last.bytes - warm.bytes) * 8 / last.time.timeIntervalSince(warm.time) / 1_000_000
    }

    /// Each transfer starts small and doubles. Many campus networks hold a download back until all
    /// of it has arrived (to check it), so one huge download showed nothing within the test time.
    nonisolated private static let firstChunk = 1_000_000
    nonisolated private static let largestChunk = 10_000_000
    nonisolated private static let smallestChunk = 250_000
    private static let gaugeWindow = 2.0

    nonisolated private static func startStream(_ session: URLSession, upload: Bool, size: Int) {
        let task: URLSessionTask
        if upload {
            var request = URLRequest(url: URL(string: "\(server)/__up")!)
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            task = session.uploadTask(with: request, from: Data(count: size))
        } else {
            task = session.dataTask(with: URL(string: "\(server)/__down?bytes=\(size)")!)
        }
        task.taskDescription = String(size)
        task.resume()
    }

    #if DEBUG
    /// A finished result for the README screenshots.
    func showDemoResult() {
        ping = 18; jitter = 3; download = 92.4; upload = 41.7
        progress = 1
        lastRecordID = UUID()
        phase = .done
    }
    #endif
}

/// Nothing came through during a transfer stage.
private struct NoDataError: Error {}

/// Counts bytes received and sent by every task in a session.
private final class TransferCounter: NSObject, URLSessionDataDelegate {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var failedCount = 0
    private var stopped = false
    var onTaskFinished: ((URLSessionTask, Error?) -> Void)?

    var total: Int64 { lock.withLock { bytes } }
    var failures: Int { lock.withLock { failedCount } }
    var isStopped: Bool { lock.withLock { stopped } }

    func stop() {
        lock.withLock { stopped = true }
    }

    /// Runs `body` only while not stopped, holding the lock so stop() can't slip in between.
    func ifRunning(_ body: () -> Void) {
        lock.withLock { if !stopped { body() } }
    }

    /// A refusal (like 403 or a network's block page) isn't test data: stop that request.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if (200..<300).contains(status) {
            completionHandler(.allow)
        } else {
            lock.withLock { failedCount += 1 }
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { bytes += Int64(data.count) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        lock.withLock { bytes += bytesSent }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // A refused response was counted above, when it was cancelled.
        if let error, (error as? URLError)?.code != .cancelled {
            lock.withLock { failedCount += 1 }
        }
        onTaskFinished?(task, error)
    }
}
