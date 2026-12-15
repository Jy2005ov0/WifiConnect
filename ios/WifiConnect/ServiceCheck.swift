import Observation
import SwiftUI

/// "Is it just me?": checks whether the sites students use most can be reached over the Wi-Fi.
@MainActor
@Observable
final class ServiceCheck {
    struct Service: Identifiable {
        let id: String
        let name: String
        let url: URL
        let symbol: String
        let color: Color
        /// Where the site may send you and still count as working (e.g. Teams goes to Microsoft's sign-in).
        let domains: [String]
    }

    enum Result: Equatable {
        case checking
        case ok(milliseconds: Int)
        /// Sent to a different page instead: usually the Wi-Fi's login page.
        case loginPage
        case failed
    }

    static let services: [Service] = [
        Service(id: "google", name: "Google", url: URL(string: "https://www.google.com/generate_204")!,
                symbol: "magnifyingglass", color: .blue, domains: ["google.com"]),
        Service(id: "youtube", name: "YouTube", url: URL(string: "https://www.youtube.com/")!,
                symbol: "play.rectangle.fill", color: .red, domains: ["youtube.com", "google.com"]),
        Service(id: "whatsapp", name: "WhatsApp", url: URL(string: "https://web.whatsapp.com/")!,
                symbol: "message.fill", color: .green, domains: ["whatsapp.com", "whatsapp.net"]),
        Service(id: "instagram", name: "Instagram", url: URL(string: "https://www.instagram.com/")!,
                symbol: "camera.fill", color: .pink, domains: ["instagram.com"]),
        Service(id: "teams", name: "Microsoft Teams", url: URL(string: "https://teams.microsoft.com/")!,
                symbol: "person.2.fill", color: .indigo,
                domains: ["microsoft.com", "microsoftonline.com", "live.com", "office.com", "cloud.microsoft"]),
        Service(id: "utar", name: "UTAR Website", url: URL(string: "https://www.utar.edu.my/")!,
                symbol: "building.columns.fill", color: .orange, domains: ["utar.edu.my"]),
        Service(id: "portal", name: "UTAR Portal", url: URL(string: "https://portal.utar.edu.my/")!,
                symbol: "graduationcap.fill", color: .teal, domains: ["utar.edu.my"]),
    ]

    var results: [String: Result] = [:]
    var isRunning = false

    var workingCount: Int {
        results.values.filter { if case .ok = $0 { return true } else { return false } }.count
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        for service in Self.services { results[service.id] = .checking }
        await withTaskGroup(of: (String, Result).self) { group in
            for service in Self.services {
                group.addTask { (service.id, await Self.check(service)) }
            }
            for await (id, result) in group {
                withAnimation(.snappy) { results[id] = result }
            }
        }
        isRunning = false
    }

    #if DEBUG
    /// Finished results for the README screenshots.
    func showDemoResults() {
        let times = [38, 64, 52, 71, 95, 120, 140]
        for (service, time) in zip(Self.services, times) { results[service.id] = .ok(milliseconds: time) }
        results["portal"] = .failed
    }
    #endif

    nonisolated private static func check(_ service: Service) async -> Result {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = false // The Wi-Fi only: that's what's being checked.
        config.timeoutIntervalForRequest = 8
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let start = Date()
        do {
            // Only the answer's headers are needed, not the whole page.
            let (_, response) = try await session.bytes(from: service.url)
            let milliseconds = Int(Date().timeIntervalSince(start) * 1000)
            let host = response.url?.host?.lowercased() ?? ""
            let expected = service.domains.contains { host == $0 || host.hasSuffix("." + $0) }
            return expected ? .ok(milliseconds: milliseconds) : .loginPage
        } catch {
            return .failed
        }
    }
}

struct ServiceCheckView: View {
    @State private var check = ServiceCheck()
    /// False when pushed from TapIn's Tools page, which has a back button.
    var showsDone = true
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: summarySymbol)
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(summaryColor)
                        .contentTransition(.symbolEffect(.replace))
                    Text(summaryTitle)
                        .font(.title2.weight(.heavy))
                        .multilineTextAlignment(.center)
                    Text(summaryDetail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .animation(.default, value: check.isRunning)
            }

            Section {
                ForEach(ServiceCheck.services) { service in
                    HStack(spacing: 14) {
                        Image(systemName: service.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(service.color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text(verbatim: service.name)
                        Spacer(minLength: 8)
                        status(check.results[service.id])
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("Checked over the Wi-Fi only. A site that's down for everyone shows as not reachable too.")
            }

            Section {
                Button {
                    Task { await check.run() }
                } label: {
                    Text("Check Again")
                        .frame(maxWidth: .infinity)
                }
                .disabled(check.isRunning)
            }
        }
        .navigationTitle("Check Services")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .sensoryFeedback(trigger: check.isRunning) { old, new in old && !new ? .success : nil }
        .task {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "demoState") != nil {
                check.showDemoResults()
                return
            }
            #endif
            await check.run()
        }
    }

    @ViewBuilder
    private func status(_ result: ServiceCheck.Result?) -> some View {
        switch result {
        case .ok(let milliseconds):
            Label {
                Text("\(milliseconds) ms")
            } icon: {
                Circle().fill(.green).frame(width: 9, height: 9)
            }
            .labelStyle(StatusLabelStyle())
            .foregroundStyle(.secondary)
        case .loginPage:
            Label { Text("Login Page") } icon: { Circle().fill(.orange).frame(width: 9, height: 9) }
                .labelStyle(StatusLabelStyle())
                .foregroundStyle(.orange)
        case .failed:
            Label { Text("Not Reachable") } icon: { Circle().fill(.red).frame(width: 9, height: 9) }
                .labelStyle(StatusLabelStyle())
                .foregroundStyle(.red)
        case .checking, nil:
            ProgressView()
        }
    }

    private var total: Int { ServiceCheck.services.count }

    private var summarySymbol: String {
        if check.isRunning || check.results.isEmpty { return "antenna.radiowaves.left.and.right" }
        if check.workingCount == total { return "checkmark.seal.fill" }
        return check.workingCount == 0 ? "wifi.exclamationmark" : "exclamationmark.triangle.fill"
    }

    private var summaryColor: Color {
        if check.isRunning || check.results.isEmpty { return accent.color }
        if check.workingCount == total { return .green }
        return check.workingCount == 0 ? .red : .orange
    }

    private var summaryTitle: String {
        if check.isRunning || check.results.isEmpty { return String(localized: "Checking…") }
        if check.workingCount == total { return String(localized: "Everything Works") }
        if check.workingCount == 0 { return String(localized: "Nothing Works") }
        let number = check.workingCount
        return String(localized: "\(number) of \(total) Work")
    }

    private var summaryDetail: String {
        if check.isRunning || check.results.isEmpty { return String(localized: "Testing the sites students use most.") }
        if check.workingCount == total { return String(localized: "The Wi-Fi is fine. If one app is slow, it's that app.") }
        if check.workingCount == 0 { return String(localized: "The Wi-Fi isn't letting anything through. Try signing in again.") }
        return String(localized: "The Wi-Fi works, but some sites are blocked or down.")
    }
}

/// The dot before the words, with a little space.
private struct StatusLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title.font(.subheadline.monospacedDigit())
        }
    }
}
