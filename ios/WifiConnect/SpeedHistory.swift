import Charts
import SwiftUI

/// One finished speed test, and where you were.
struct SpeedRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var download: Double
    var upload: Double
    var ping: Double
    var place: String?
}

/// The last 200 speed tests, newest first.
enum SpeedHistory {
    private static let key = "speedHistory"
    private static let limit = 200

    static func load() -> [SpeedRecord] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SpeedRecord].self, from: data)) ?? []
    }

    static func save(_ records: [SpeedRecord]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(records.prefix(limit))), forKey: key)
    }

    static func add(_ record: SpeedRecord) {
        save([record] + load())
    }

    static func setPlace(_ place: String?, for id: UUID) {
        var records = load()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].place = place
        save(records)
    }

    /// Places you've used, most recent first, then a few common ones.
    static func places() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let suggested = [String(localized: "Library"), String(localized: "Lecture Hall"),
                         String(localized: "Cafeteria"), String(localized: "Hostel")]
        for place in load().compactMap(\.place) + suggested where seen.insert(place.lowercased()).inserted {
            result.append(place)
        }
        return result
    }

    struct Spot: Identifiable {
        var id: String { place }
        let place: String
        let download: Double
        let upload: Double
        let tests: Int
    }

    /// Average speeds per place, fastest download first.
    static func bestSpots(_ records: [SpeedRecord]) -> [Spot] {
        let named = records.filter { $0.place != nil }
        let byPlace: [String: [SpeedRecord]] = Dictionary(grouping: named, by: { $0.place ?? "" })
        var spots: [Spot] = []
        for (place, tests) in byPlace {
            let count = Double(tests.count)
            let download: Double = tests.reduce(0.0) { $0 + $1.download } / count
            let upload: Double = tests.reduce(0.0) { $0 + $1.upload } / count
            spots.append(Spot(place: place, download: download, upload: upload, tests: tests.count))
        }
        return spots.sorted { $0.download > $1.download }
    }

    #if DEBUG
    /// Sample tests for the README screenshots.
    static func seedDemo() {
        let now = Date()
        let samples: [(String, Double, Double, Double, Double)] = [
            ("Library", 92, 42, 18, 0.1), ("Cafeteria", 38, 21, 31, 3), ("Library", 104, 48, 16, 26),
            ("Lecture Hall", 61, 30, 22, 50), ("Hostel", 24, 12, 45, 75), ("Cafeteria", 44, 19, 29, 100),
        ]
        save(samples.map { place, down, up, ping, hoursAgo in
            SpeedRecord(date: now.addingTimeInterval(-hoursAgo * 3600), download: down, upload: up, ping: ping,
                        place: place)
        })
    }
    #endif
}

/// Asks where you are after a test, so the history can show the fastest places on campus.
struct PlacePicker: View {
    let recordID: UUID
    @State private var places = SpeedHistory.places()
    @State private var chosen: String?
    @State private var addingPlace = false
    @State private var newPlace = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Where Are You?", systemImage: "mappin.and.ellipse")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(places, id: \.self) { place in
                        chip(place, selected: chosen == place) { choose(chosen == place ? nil : place) }
                    }
                    Button {
                        newPlace = ""
                        addingPlace = true
                    } label: {
                        Label("Other", systemImage: "plus")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollClipDisabled()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .alert("Name This Place", isPresented: $addingPlace) {
            TextField("e.g. Block D, level 2", text: $newPlace)
            Button("Save") {
                let place = newPlace.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !place.isEmpty else { return }
                if !places.contains(place) { places.insert(place, at: 0) }
                choose(place)
            }
            Button("Cancel", role: .cancel) {}
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func choose(_ place: String?) {
        withAnimation(.snappy) { chosen = place }
        SpeedHistory.setPlace(place, for: recordID)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(Color.primary.opacity(0.06)), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Past speed tests, with the fastest places on campus.
struct SpeedHistoryView: View {
    @State private var records = SpeedHistory.load()
    @State private var confirmClear = false
    @AppStorage(AccentChoice.storageKey) private var accent: AccentChoice = .blue

    var body: some View {
        List {
            let spots = SpeedHistory.bestSpots(records)
            if !spots.isEmpty {
                Section {
                    Chart(spots.prefix(6)) { spot in
                        BarMark(x: .value("Mbps", spot.download), y: .value("Place", spot.place))
                            .foregroundStyle(accent.color.gradient)
                            .cornerRadius(6)
                            .annotation(position: .trailing) {
                                Text(verbatim: SpeedTest.format(spot.download))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(min(spots.count, 6)) * 38 + 10)
                    .padding(.vertical, 6)
                } header: {
                    Text("Best Spots")
                } footer: {
                    Text("Average download speed in Mbps at each place you named.")
                }
            }

            Section {
                if records.isEmpty {
                    Text("No speed tests yet. Run one, then pick where you are.")
                        .foregroundStyle(.secondary)
                }
                ForEach(records) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(verbatim: record.place ?? String(localized: "Unnamed Place"))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(record.place == nil ? .secondary : .primary)
                            Spacer()
                            Text(record.date, format: .relative(presentation: .named))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(verbatim: "↓ \(SpeedTest.format(record.download)) · ↑ \(SpeedTest.format(record.upload)) Mbps · \(Int(record.ping)) ms")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { offsets in
                    records.remove(atOffsets: offsets)
                    SpeedHistory.save(records)
                }
            } header: {
                Text("Recent Tests")
            }
        }
        .navigationTitle("Speed History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !records.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear", role: .destructive) { confirmClear = true }
                }
            }
        }
        .confirmationDialog("Clear speed history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                records = []
                SpeedHistory.save([])
            }
        }
        .onAppear { records = SpeedHistory.load() }
    }
}
