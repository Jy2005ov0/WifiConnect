import Charts
import SwiftUI

/// Numbers and charts from your sign-in history.
struct StatsView: View {
    @State private var entries = History.load()
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue
    @Environment(\.dismiss) private var dismiss
    /// False inside TapIn's tabs, where there's nothing to close.
    var showsDone = true

    var body: some View {
        let stats = Stats(entries: entries)
        let total = entries.count
        ScrollView {
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(symbol: "checkmark.circle.fill", color: .green, value: "\(stats.signIns)", label: "Total Sign-Ins")
                    StatTile(symbol: "percent", color: .blue,
                             value: stats.successRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", label: "Success Rate")
                    StatTile(symbol: "bolt.fill", color: .orange,
                             value: stats.averageSeconds.map { String(format: "%.1f s", $0) } ?? "–", label: "Average Sign-In Time")
                    StatTile(symbol: "wand.and.stars", color: .purple,
                             value: stats.automaticShare.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", label: "Signed In Automatically")
                }

                ChartCard(title: "Sign-Ins per Week") {
                    Chart(stats.weeks) { week in
                        BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Sign-ins", week.count))
                            .foregroundStyle(accent.color.gradient)
                            .cornerRadius(5)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                    .frame(height: 170)
                }

                ChartCard(title: "Busiest Times of Day") {
                    Chart(stats.hours) { hour in
                        BarMark(x: .value("Hour", hour.hour), y: .value("Sign-ins", hour.count))
                            .foregroundStyle(Color.orange.gradient)
                            .cornerRadius(3)
                    }
                    .chartXScale(domain: 0...23)
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                            AxisValueLabel {
                                if let hour = value.as(Int.self) {
                                    Text(Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now,
                                         format: .dateTime.hour())
                                }
                            }
                        }
                    }
                    .frame(height: 150)
                }

                Text("From your last \(total) sign-ins on this phone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Stats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .onAppear { entries = History.load() }
    }
}

/// The numbers behind the page.
private struct Stats {
    struct Week: Identifiable {
        var id: Date { start }
        let start: Date
        let count: Int
    }

    struct Hour: Identifiable {
        var id: Int { hour }
        let hour: Int
        let count: Int
    }

    let signIns: Int
    let successRate: Double?
    let averageSeconds: Double?
    let automaticShare: Double?
    let weeks: [Week]
    let hours: [Hour]

    init(entries: [HistoryEntry], now: Date = .now) {
        let signedIn = entries.filter { $0.result == .signedIn }
        let attempts = entries.filter { $0.result == .signedIn || $0.result == .alreadyOnline || $0.result == .failed }
        let successes = attempts.filter { $0.result != .failed }
        signIns = signedIn.count
        successRate = attempts.isEmpty ? nil : Double(successes.count) / Double(attempts.count)
        averageSeconds = signedIn.isEmpty ? nil : signedIn.map(\.duration).reduce(0, +) / Double(signedIn.count)
        automaticShare = signedIn.isEmpty ? nil : Double(signedIn.filter { $0.trigger != .app }.count) / Double(signedIn.count)

        // The last 8 weeks, oldest first, including empty ones.
        let calendar = Calendar.current
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        weeks = (0..<8).reversed().map { back in
            let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek) ?? thisWeek
            let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) ?? start
            return Week(start: start, count: signedIn.filter { $0.date >= start && $0.date < end }.count)
        }
        let byHour = Dictionary(grouping: successes, by: { calendar.component(.hour, from: $0.date) })
        hours = (0..<24).map { Hour(hour: $0, count: byHour[$0]?.count ?? 0) }
    }
}

private struct StatTile: View {
    let symbol: String
    let color: Color
    let value: String
    let label: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .padding(.bottom, 4)
            Text(verbatim: value)
                .font(.title2.weight(.heavy))
                .tracking(-0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct ChartCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
