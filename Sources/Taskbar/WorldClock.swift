import AppKit
import SwiftUI

/// The cities shown under the calendar. Kept between launches.
@MainActor
final class WorldClockModel: ObservableObject {
    static let shared = WorldClockModel()
    private static let key = "worldClockCities"

    /// Time zone IDs, such as "Europe/London".
    @Published private(set) var cities: [String]
    @Published var isAdding = false
    @Published var search = ""

    private init() {
        cities = UserDefaults.standard.stringArray(forKey: Self.key) ?? ["Europe/London", "America/New_York"]
    }

    func add(_ id: String) {
        if !cities.contains(id) { cities.append(id) }
        isAdding = false
        search = ""
        save()
    }

    func remove(_ id: String) {
        cities.removeAll { $0 == id }
        save()
    }

    func move(_ id: String, by offset: Int) {
        guard let index = cities.firstIndex(of: id), cities.indices.contains(index + offset) else { return }
        cities.swapAt(index, index + offset)
        save()
    }

    private func save() {
        UserDefaults.standard.set(cities, forKey: Self.key)
    }

    /// "New York" from "America/New_York".
    static func cityName(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    /// Time zones whose city, region or name matches what's typed.
    func matches() -> [String] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        return TimeZone.knownTimeZoneIdentifiers
            .filter { id in
                guard id.contains("/"), !cities.contains(id) else { return false }
                let name = TimeZone(identifier: id)?.localizedName(for: .generic, locale: .current) ?? ""
                return Self.cityName(id).localizedCaseInsensitiveContains(query)
                    || id.localizedCaseInsensitiveContains(query)
                    || name.localizedCaseInsensitiveContains(query)
            }
            .sorted { Self.cityName($0).localizedCaseInsensitiveCompare(Self.cityName($1)) == .orderedAscending }
            .prefix(5)
            .map { $0 }
    }

    /// The height the world clock adds to the calendar flyout.
    var height: CGFloat {
        let rows = CGFloat(max(cities.count, 1)) * 21
        let adding: CGFloat = isAdding ? 34 + CGFloat(max(matches().count, 1)) * 22 : 0
        return 30 + rows + adding + 8
    }
}

struct WorldClockView: View {
    @ObservedObject var model: WorldClockModel
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("World Clock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                FlyoutIconButton(icon: model.isAdding ? .x : .plus, help: model.isAdding ? "Cancel" : "Add a city") {
                    model.isAdding.toggle()
                    model.search = ""
                }
                .foregroundStyle(.secondary)
            }
            .frame(height: 30)

            if model.isAdding {
                TextField("City or time zone", text: $model.search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
                    .focused($searching)
                    .onAppear { searching = true }
                    .onSubmit { if let first = model.matches().first { model.add(first) } }
                    .padding(.bottom, 8)
                let matches = model.matches()
                if matches.isEmpty {
                    Text(model.search.isEmpty ? "Type a city, such as Tokyo." : "No city by that name.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .frame(height: 22)
                }
                ForEach(matches, id: \.self) { id in
                    Button { model.add(id) } label: {
                        HStack {
                            Text(WorldClockModel.cityName(id))
                            Text(id.split(separator: "/").first.map(String.init) ?? "")
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .font(.system(size: 12))
                        .frame(height: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    if model.cities.isEmpty && !model.isAdding {
                        Text("Add cities to see their time here.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 21)
                    }
                    ForEach(model.cities, id: \.self) { id in
                        WorldClockRow(id: id, now: context.date, model: model)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct WorldClockRow: View {
    let id: String
    let now: Date
    @ObservedObject var model: WorldClockModel
    @State private var hover = false

    var body: some View {
        let zone = TimeZone(identifier: id) ?? .current
        HStack(spacing: 6) {
            Text(WorldClockModel.cityName(id))
                .font(.system(size: 12))
                .lineLimit(1)
            Text(offset(zone))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 4)
            Text(dayWord(zone))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(time(in: zone))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
            if hover {
                Button { model.remove(id) } label: {
                    LucideIcon(.x, size: 10, weight: 2.5)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove \(WorldClockModel.cityName(id))")
                .accessibilityLabel("Remove \(WorldClockModel.cityName(id))")
            }
        }
        .frame(height: 21)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(zone.localizedName(for: .generic, locale: .current) ?? id)
        .contextMenu {
            Button("Copy \"\(WorldClockModel.cityName(id)) \(time(in: zone))\"") {
                copyToPasteboard("\(WorldClockModel.cityName(id)) \(time(in: zone))")
            }
            Button("Move Up") { model.move(id, by: -1) }
                .disabled(model.cities.first == id)
            Button("Move Down") { model.move(id, by: 1) }
                .disabled(model.cities.last == id)
            Divider()
            Button("Remove") { model.remove(id) }
        }
    }

    private func time(in zone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return now.formatted(style)
    }

    /// "+5 h" or "−9.5 h" against the time here.
    private func offset(_ zone: TimeZone) -> String {
        let hours = Double(zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        if hours == 0 { return "same time" }
        let amount = hours.magnitude.formatted(.number.precision(.fractionLength(0...2)))
        return "\(hours > 0 ? "+" : "−")\(amount) h"
    }

    /// Their day, if it isn't today here.
    private func dayWord(_ zone: TimeZone) -> String {
        var theirs = Calendar.current
        theirs.timeZone = zone
        let their = theirs.dateComponents([.year, .month, .day], from: now)
        let ours = Calendar.current.dateComponents([.year, .month, .day], from: now)
        guard let theirDate = Calendar.current.date(from: their), let ourDate = Calendar.current.date(from: ours) else { return "" }
        let difference = Calendar.current.dateComponents([.day], from: ourDate, to: theirDate).day ?? 0
        return difference == 0 ? "" : difference > 0 ? "Tomorrow" : "Yesterday"
    }
}
