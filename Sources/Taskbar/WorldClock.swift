import AppKit
import SwiftUI

/// The cities shown under the calendar. Kept between launches.
///
/// Adding one searches two ways. At once, without going online: the cities
/// time zones are named after (Kolkata, New York), countries (India) and
/// abbreviations (IST). And any city or town anywhere, through Open-Meteo's
/// place search, as the Weather widget does: Thrissur keeps India's time,
/// though no time zone is named after it.
@MainActor
final class WorldClockModel: ObservableObject {
    static let shared = WorldClockModel()
    private static let key = "worldClockCities"
    /// How many places a search shows.
    static let matchLimit = 6

    struct City: Hashable, Identifiable {
        var name: String
        /// State and country, such as "Kerala, India". May be empty.
        var region: String
        /// A time zone ID, such as "Asia/Kolkata".
        var zone: String

        var id: String { "\(name)|\(zone)" }
        var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }
        /// "Thrissur, Kerala, India".
        var fullName: String { region.isEmpty ? name : "\(name), \(region)" }
        var saved: [String: String] { ["name": name, "region": region, "zone": zone] }

        init(name: String, region: String, zone: String) {
            self.name = name
            self.region = region
            self.zone = zone
        }

        /// The city a time zone is named after: London for "Europe/London".
        init?(zone: String) {
            if let known = WorldClockModel.zoneCities.first(where: { $0.city.zone == zone }) {
                self = known.city
            } else if TimeZone(identifier: zone) != nil {
                self.init(name: WorldClockModel.cityName(zone), region: "", zone: zone)
            } else {
                return nil
            }
        }

        /// A place Open-Meteo found, if it said which time zone it keeps.
        init?(place: WeatherModel.Place) {
            guard !place.timeZone.isEmpty, TimeZone(identifier: place.timeZone) != nil else { return nil }
            self.init(name: place.name, region: place.region, zone: place.timeZone)
        }
    }

    @Published private(set) var cities: [City]
    /// The calendar shows the search in place of the month.
    @Published var isAdding = false {
        didSet { if !isAdding { search = "" } }
    }
    @Published var search = "" {
        didSet { if search != oldValue { searchChanged() } }
    }
    @Published private(set) var matches: [City] = []
    /// The match Return adds. The arrow keys and the pointer move it.
    @Published var selection = 0
    @Published private(set) var isSearching = false
    @Published private(set) var searchFailed = false
    /// What the search found that's on the clock already, so not in `matches`.
    @Published private(set) var alreadyAdded: [City] = []

    /// What Open-Meteo found for the search.
    private var towns: [City] = []
    private var searching: Task<Void, Never>?

    private init() {
        cities = Self.cities(from: UserDefaults.standard.object(forKey: Self.key))
    }

    func add(_ city: City) {
        if !cities.contains(where: { $0.id == city.id }) { cities.append(city) }
        isAdding = false
        save()
    }

    func addSelected() {
        guard matches.indices.contains(selection) else { return }
        add(matches[selection])
    }

    func moveSelection(by offset: Int) {
        guard !matches.isEmpty else { return }
        selection = min(max(selection + offset, 0), matches.count - 1)
    }

    func remove(_ city: City) {
        cities.removeAll { $0.id == city.id }
        save()
    }

    func move(_ city: City, by offset: Int) {
        guard let index = cities.firstIndex(of: city), cities.indices.contains(index + offset) else { return }
        cities.swapAt(index, index + offset)
        save()
    }

    private func save() {
        UserDefaults.standard.set(cities.map(\.saved), forKey: Self.key)
    }

    /// The height the world clock adds to the calendar flyout.
    var height: CGFloat {
        30 + CGFloat(max(cities.count, 1)) * 21 + 8
    }

    // MARK: Searching

    private func searchChanged() {
        searching?.cancel()
        towns = []
        searchFailed = false
        updateMatches(keepingSelection: false)
        let text = search.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else {
            isSearching = false
            return
        }
        isSearching = true
        searching = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let found = try? await WeatherModel.findPlaces(text, count: 8)
            guard !Task.isCancelled, let self else { return }
            self.towns = (found ?? []).compactMap(City.init(place:))
            self.searchFailed = found == nil
            self.isSearching = false
            self.updateMatches(keepingSelection: true)
        }
    }

    /// Towns arriving keep the highlight on the match it was on.
    private func updateMatches(keepingSelection: Bool) {
        let selected = keepingSelection && matches.indices.contains(selection) ? matches[selection].id : nil
        let zones = Self.zoneMatches(search)
        matches = Self.merge(strong: zones.strong, towns: towns, weak: zones.weak, leaving: cities, limit: Self.matchLimit)
        let found = Set((zones.strong + towns + zones.weak).map(Self.sameness))
        alreadyAdded = cities.filter { found.contains(Self.sameness($0)) }
        selection = selected.flatMap { id in matches.firstIndex { $0.id == id } } ?? 0
    }

    // MARK: Cities, countries and time zones (tested)

    /// A city a time zone is named after, and what else finds it.
    struct ZoneCity {
        var city: City
        /// Folded (see `WeatherModel.folded`), like what's typed.
        var name: String
        var country: String
        /// Such as "ist" for India and "pst" for Los Angeles.
        var abbreviations: [String]
        /// The zone's name ("india standard time") and ID.
        var others: [String]
    }

    nonisolated static let zoneCities = makeZoneCities(
        countries: countryCodes(in: (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? ""),
        locale: .current
    )

    nonisolated static func makeZoneCities(countries: [String: String], locale: Locale) -> [ZoneCity] {
        var abbreviations: [String: [String]] = [:]
        for (abbreviation, zone) in TimeZone.abbreviationDictionary {
            abbreviations[zone, default: []].append(WeatherModel.folded(abbreviation))
        }
        // The table's names are current (Kolkata, Kyiv); Foundation's own list
        // still has some old ones (Calcutta, Kiev), so it's only the fallback.
        let ids = countries.isEmpty ? TimeZone.knownTimeZoneIdentifiers : countries.keys.sorted()
        var list = ids.compactMap { id -> ZoneCity? in
            guard id.contains("/"), !id.hasPrefix("Etc/"), let zone = TimeZone(identifier: id) else { return nil }
            let name = cityName(id)
            let country = countries[id].flatMap { locale.localizedString(forRegionCode: $0) } ?? ""
            let zoneName = zone.localizedName(for: .generic, locale: locale) ?? ""
            return ZoneCity(city: City(name: name, region: country, zone: id),
                            name: WeatherModel.folded(name), country: WeatherModel.folded(country),
                            abbreviations: abbreviations[id] ?? [],
                            others: [WeatherModel.folded(zoneName), WeatherModel.folded(id)])
        }
        list.append(ZoneCity(city: City(name: "UTC", region: "Coordinated Universal Time", zone: "GMT"),
                             name: "utc", country: "", abbreviations: ["utc", "gmt"],
                             others: ["coordinated universal time", "greenwich mean time"]))
        return list
    }

    /// Each time zone's country, from the time zone table macOS keeps
    /// (/usr/share/zoneinfo/zone.tab): "IN" for "Asia/Kolkata".
    nonisolated static func countryCodes(in table: String) -> [String: String] {
        var codes: [String: String] = [:]
        for line in table.split(separator: "\n") where !line.hasPrefix("#") {
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count >= 3 else { continue }
            codes[String(columns[2])] = String(columns[0])
        }
        return codes
    }

    /// "New York" from "America/New_York".
    nonisolated static func cityName(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    /// What's typed, matched without going online. Strong matches go above the
    /// towns Open-Meteo finds: first a city, country or abbreviation typed in
    /// full ("India" before Indianapolis), then a city that starts with it.
    /// Weak ones go below: a later word of a city's name, the start of a
    /// country's, or the zone's name ("Pacific").
    nonisolated static func zoneMatches(_ text: String, in zones: [ZoneCity] = zoneCities) -> (strong: [City], weak: [City]) {
        let typed = WeatherModel.folded(text)
        guard !typed.isEmpty else { return ([], []) }
        func startsAWord(_ phrase: String) -> Bool {
            phrase.hasPrefix(typed) || phrase.split(whereSeparator: { " /-".contains($0) }).contains { $0.hasPrefix(typed) }
        }
        var exact: [City] = [], strong: [City] = [], weak: [City] = []
        for zone in zones {
            if zone.name == typed || zone.country == typed || (typed.count >= 2 && zone.abbreviations.contains(typed)) {
                exact.append(zone.city)
            } else if zone.name.hasPrefix(typed) {
                strong.append(zone.city)
            } else if startsAWord(zone.name) || (typed.count >= 2 && zone.country.hasPrefix(typed))
                        || (typed.count >= 3 && zone.others.contains(where: startsAWord)) {
                weak.append(zone.city)
            }
        }
        let byName: (City, City) -> Bool = { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return (exact.sorted(by: byName) + strong.sorted(by: byName), weak.sorted(by: byName))
    }

    /// The matches to show, best first, each place once and none already on
    /// the clock. A town that's also a time zone's city keeps its place in the
    /// list, with the town's fuller region ("West Bengal, India").
    nonisolated static func merge(strong: [City], towns: [City], weak: [City], leaving existing: [City], limit: Int) -> [City] {
        let key = sameness
        let taken = Set(existing.map(key))
        var result: [City] = []
        var positions: [String: Int] = [:]
        for city in strong + towns + weak where !taken.contains(key(city)) {
            if let index = positions[key(city)] {
                if city.region.count > result[index].region.count { result[index].region = city.region }
                continue
            }
            positions[key(city)] = result.count
            result.append(city)
        }
        return Array(result.prefix(limit))
    }

    /// Two places are the same clock if they have the same name and time zone.
    nonisolated static func sameness(_ city: City) -> String {
        "\(WeatherModel.folded(city.name))|\(city.zone)"
    }

    /// The cities as saved. Before 1.4 each was only its time zone's ID.
    nonisolated static func cities(from saved: Any?) -> [City] {
        guard let list = saved as? [Any] else { return ["Europe/London", "America/New_York"].compactMap(City.init(zone:)) }
        return list.compactMap { item in
            if let zone = item as? String { return City(zone: zone) }
            guard let entry = item as? [String: Any], let name = entry["name"] as? String, !name.isEmpty,
                  let zone = entry["zone"] as? String, TimeZone(identifier: zone) != nil else { return nil }
            return City(name: name, region: entry["region"] as? String ?? "", zone: zone)
        }
    }

    // MARK: Times

    nonisolated static func time(_ date: Date, in zone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// "+5 h" or "−5.5 h" against the time here.
    nonisolated static func offset(_ date: Date, to zone: TimeZone, from here: TimeZone = .current) -> String {
        let hours = Double(zone.secondsFromGMT(for: date) - here.secondsFromGMT(for: date)) / 3600
        if hours == 0 { return "same time" }
        let amount = hours.magnitude.formatted(.number.precision(.fractionLength(0...2)))
        return "\(hours > 0 ? "+" : "−")\(amount) h"
    }

    /// Their day, if it isn't today here.
    nonisolated static func dayWord(_ date: Date, in zone: TimeZone, from here: TimeZone = .current) -> String {
        var theirs = Calendar(identifier: .gregorian)
        theirs.timeZone = zone
        var ours = theirs
        ours.timeZone = here
        let their = theirs.dateComponents([.year, .month, .day], from: date)
        let our = ours.dateComponents([.year, .month, .day], from: date)
        guard let theirDay = ours.date(from: their), let ourDay = ours.date(from: our) else { return "" }
        let difference = ours.dateComponents([.day], from: ourDay, to: theirDay).day ?? 0
        return difference == 0 ? "" : difference > 0 ? "Tomorrow" : "Yesterday"
    }
}

// MARK: - Views

/// The cities and their times, under the calendar.
struct WorldClockView: View {
    @ObservedObject var model: WorldClockModel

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
                }
                .foregroundStyle(.secondary)
            }
            .frame(height: 30)

            TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    if model.cities.isEmpty {
                        Button("Add a city to see its time here.") { model.isAdding = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 21)
                    }
                    ForEach(model.cities) { city in
                        WorldClockRow(city: city, now: context.date, model: model)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct WorldClockRow: View {
    let city: WorldClockModel.City
    let now: Date
    @ObservedObject var model: WorldClockModel
    @State private var hover = false

    var body: some View {
        let zone = city.timeZone
        let time = WorldClockModel.time(now, in: zone)
        HStack(spacing: 6) {
            Text(city.name)
                .font(.system(size: 12))
                .lineLimit(1)
            Text(WorldClockModel.offset(now, to: zone))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 4)
            Text(WorldClockModel.dayWord(now, in: zone))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(time)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
            if hover {
                Button { model.remove(city) } label: {
                    LucideIcon(.x, size: 10, weight: 2.5)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove \(city.name)")
                .accessibilityLabel("Remove \(city.name)")
            }
        }
        .frame(height: 21)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help([city.fullName, zone.localizedName(for: .generic, locale: .current) ?? city.zone].joined(separator: " · "))
        .contextMenu {
            Button("Copy \"\(city.name) \(time)\"") {
                copyToPasteboard("\(city.name) \(time)")
            }
            Button("Move Up") { model.move(city, by: -1) }
                .disabled(model.cities.first == city)
            Button("Move Down") { model.move(city, by: 1) }
                .disabled(model.cities.last == city)
            Divider()
            Button("Add a City…") { model.isAdding = true }
            Button("Remove") { model.remove(city) }
        }
    }
}

/// Finding a city to add, in the calendar's place.
struct WorldClockSearchView: View {
    @ObservedObject var model: WorldClockModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Add a City")
                .font(.system(size: 13, weight: .semibold))
                .padding(.leading, 6)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            TextField("City, town, country or time zone", text: $model.search)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(.horizontal, 6)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
                .focused($focused)
                .onAppear { focused = true }
                .onSubmit { model.addSelected() }
                .padding(.top, 8)
                .padding(.bottom, 6)

            if model.matches.isEmpty {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
            }
            TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    ForEach(Array(model.matches.enumerated()), id: \.element.id) { index, city in
                        CityMatchRow(city: city, now: context.date, isSelected: index == model.selection) {
                            model.add(city)
                        }
                        .onHover { if $0 { model.selection = index } }
                    }
                }
            }
            if !model.matches.isEmpty, model.matches.count < WorldClockModel.matchLimit, model.searchFailed {
                Text("Can't look up towns right now. Check you're online.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
    }

    private var status: String {
        let text = model.search.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            return "Any city or town, such as Thrissur. Or a country or time zone, such as India or IST."
        }
        if text.count < 2 { return "Keep typing…" }
        if model.isSearching { return "Searching…" }
        if let city = model.alreadyAdded.first { return "\(city.name) is on the clock already." }
        if model.searchFailed { return "Can't look up towns right now. Check you're online." }
        return "Nothing called “\(text)”. Try its first few letters."
    }
}

private struct CityMatchRow: View {
    let city: WorldClockModel.City
    let now: Date
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let time = WorldClockModel.time(now, in: city.timeZone)
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(city.name)
                        .font(.system(size: 12.5, weight: .medium))
                    if !city.region.isEmpty {
                        Text(city.region)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(time)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                    Text(WorldClockModel.offset(now, to: city.timeZone))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.22) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(city.fullName), \(time)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
