import AppKit
import SwiftUI

// MARK: - Model

/// The Weather widget: the temperature in the tray, and the next few hours and
/// the week ahead in its flyout. Forecasts come from Open-Meteo (open-meteo.com),
/// which needs no account. It's sent the chosen city's position and the units,
/// and nothing else. Every 30 minutes while the widget is in the tray; the last
/// forecast is kept, so the tray shows it at once after a restart.
@MainActor
final class WeatherModel: ObservableObject {
    static let shared = WeatherModel()
    private static let placeKey = "weatherPlace"
    private static let forecastKey = "weatherForecast"
    private static let refreshInterval: TimeInterval = 30 * 60

    struct Place: Codable, Equatable, Identifiable {
        var name: String
        /// State and country, such as "Victoria, Australia".
        var region: String
        var latitude: Double
        var longitude: Double
        var timeZone: String
        var id: String { "\(latitude),\(longitude)" }
    }

    struct Conditions: Codable, Equatable {
        var temperature: Double
        var feelsLike: Double
        var humidity: Int
        var wind: Double
        /// A WMO weather code, as Open-Meteo gives it.
        var code: Int
        var isDay: Bool
    }

    struct Hour: Codable, Equatable, Identifiable {
        var time: Date
        var temperature: Double
        var code: Int
        var rainChance: Int?
        var isDay: Bool
        var id: Date { time }
    }

    struct Day: Codable, Equatable, Identifiable {
        /// Midnight, at the place.
        var date: Date
        var code: Int
        var high: Double
        var low: Double
        var rainChance: Int?
        var sunrise: Date?
        var sunset: Date?
        var id: Date { date }
    }

    struct Units: Codable, Equatable {
        var fahrenheit: Bool
        var mph: Bool
    }

    struct Forecast: Codable, Equatable {
        /// The city it's for, so a new choice never shows the old city's weather.
        var place: Place
        var units: Units
        var fetched: Date
        var timeZone: String
        var now: Conditions
        var hours: [Hour]
        var days: [Day]
    }

    @Published private(set) var place: Place?
    @Published private(set) var forecast: Forecast?
    @Published private(set) var problem: String?
    @Published private(set) var isLoading = false

    /// The flyout shows the city search in place of the forecast.
    @Published var isChoosingPlace = false {
        didSet { if !isChoosingPlace { search = "" } }
    }
    @Published var search = "" {
        didSet { if search != oldValue { searchSoon() } }
    }
    @Published private(set) var matches: [Place] = []
    @Published private(set) var isSearching = false
    @Published private(set) var searchFailed = false

    private var timer: Timer?
    private var retry: Timer?
    private var wakeObserver: Any?
    private var loading: Task<Void, Never>?
    private var searching: Task<Void, Never>?

    private init() {
        let defaults = UserDefaults.standard
        place = defaults.data(forKey: Self.placeKey).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        forecast = defaults.data(forKey: Self.forecastKey).flatMap { try? JSONDecoder().decode(Forecast.self, from: $0) }
    }

    /// While the widget is in the tray.
    func start() {
        guard timer == nil else { return }
        refreshIfStale()
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { _ in
            MainActor.assumeIsolated { WeatherModel.shared.refresh() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            // Give the network a moment to come back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                MainActor.assumeIsolated { WeatherModel.shared.refreshIfStale() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        retry?.invalidate()
        retry = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        loading?.cancel()
        loading = nil
    }

    /// The forecast for the chosen city, however old.
    var shown: Forecast? {
        guard let forecast, forecast.place == place else { return nil }
        return forecast
    }

    /// The forecast, if it's recent enough to put a temperature in the tray.
    var current: Forecast? {
        guard let shown, Date().timeIntervalSince(shown.fetched) < 3 * 3600 else { return nil }
        return shown
    }

    var summary: String {
        guard let current else { return "Weather" }
        let name = current.place.name
        return "Weather in \(name): \(Self.degrees(current.now.temperature)), \(Self.describe(code: current.now.code).lowercased())"
    }

    func refreshIfStale() {
        guard let shown, shown.units == Self.units,
              Date().timeIntervalSince(shown.fetched) < Self.refreshInterval - 60 else {
            refresh()
            return
        }
    }

    func refresh() {
        guard loading == nil else { return }
        retry?.invalidate()
        retry = nil
        loading = Task { [weak self] in
            await self?.load()
            self?.loading = nil
        }
    }

    func choose(_ place: Place) {
        self.place = place
        if let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: Self.placeKey)
        }
        isChoosingPlace = false
        problem = nil
        loading?.cancel()
        loading = nil
        refresh()
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if place == nil, let guess = try await Self.guessPlace() {
                guard !Task.isCancelled else { return }
                choosePlaceQuietly(guess)
            }
            guard let place else {
                problem = "Choose a city to see its weather."
                return
            }
            let forecast = try await Self.fetchForecast(for: place, units: Self.units)
            guard !Task.isCancelled, place == self.place else { return }
            self.forecast = forecast
            problem = nil
            if let data = try? JSONEncoder().encode(forecast) {
                UserDefaults.standard.set(data, forKey: Self.forecastKey)
            }
        } catch {
            guard !Task.isCancelled else { return }
            TaskbarLog.write("Weather: \(error.localizedDescription)")
            problem = (error as? Problem)?.errorDescription ?? "Can't get the weather. Check you're online."
            // Try again in a few minutes rather than waiting half an hour.
            let retry = Timer(timeInterval: 5 * 60, repeats: false) { _ in
                MainActor.assumeIsolated { WeatherModel.shared.refresh() }
            }
            RunLoop.main.add(retry, forMode: .common)
            self.retry = retry
        }
    }

    /// The city guessed from this Mac's time zone, kept as if chosen.
    private func choosePlaceQuietly(_ place: Place) {
        self.place = place
        if let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: Self.placeKey)
        }
    }

    private func searchSoon() {
        searching?.cancel()
        let text = search.trimmingCharacters(in: .whitespaces)
        searchFailed = false
        guard text.count >= 2 else {
            matches = []
            isSearching = false
            return
        }
        isSearching = true
        searching = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let found = try? await Self.findPlaces(text, count: 6)
            guard !Task.isCancelled, let self else { return }
            self.matches = found ?? []
            self.searchFailed = found == nil
            self.isSearching = false
        }
    }

    // MARK: Open-Meteo

    enum Problem: LocalizedError {
        case server(Int)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .server(429): return "The weather service is busy. Trying again soon."
            case .server: return "The weather service isn't answering. Trying again soon."
            case .unreadable: return "The weather service sent something unexpected."
            }
        }
    }

    /// No cookies or cache kept on disk.
    nonisolated private static let session = URLSession(configuration: .ephemeral)

    /// Fahrenheit if you chose it in System Settings › General › Language & Region,
    /// or your region uses it; miles an hour in the US and UK.
    nonisolated static var units: Units {
        let system = Locale.current.measurementSystem
        let fahrenheit = UserDefaults.standard.string(forKey: "AppleTemperatureUnit").map { $0 == "Fahrenheit" }
            ?? (system == .us)
        return Units(fahrenheit: fahrenheit, mph: system == .us || system == .uk)
    }

    nonisolated private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Spacebar/\(Updater.currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard status == 200 else { throw Problem.server(status) }
        return data
    }

    nonisolated static func forecastURL(for place: Place, units: Units) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", place.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "6"),
            URLQueryItem(name: "forecast_hours", value: "12"),
            URLQueryItem(name: "temperature_unit", value: units.fahrenheit ? "fahrenheit" : "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: units.mph ? "mph" : "kmh"),
        ]
        return components.url!
    }

    nonisolated static func fetchForecast(for place: Place, units: Units) async throws -> Forecast {
        let data = try await get(forecastURL(for: place, units: units))
        guard let forecast = parseForecast(data, place: place, units: units, fetched: Date()) else {
            throw Problem.unreadable
        }
        return forecast
    }

    nonisolated static func searchPlaces(_ text: String, count: Int) async throws -> [Place] {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: text),
            URLQueryItem(name: "count", value: String(count)),
            URLQueryItem(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return parsePlaces(try await get(components.url!))
    }

    /// Open-Meteo only finds names that start with what's typed, letter for
    /// letter. When that finds little, look again by the first three letters,
    /// with the first few swapped about too, and keep the names a letter or
    /// two from what was typed: Thirssur finds Thrissur, Melborne Melbourne.
    nonisolated static func findPlaces(_ text: String, count: Int) async throws -> [Place] {
        let found = try await searchPlaces(text, count: count)
        let typed = folded(text)
        guard found.count < 3, typed.count >= 4 else { return found }
        let prefixes = spellingPrefixes(typed)
        let near = await withTaskGroup(of: (Int, [Place]).self) { group in
            for (index, prefix) in prefixes.enumerated() {
                group.addTask { (index, (try? await searchPlaces(prefix, count: 100)) ?? []) }
            }
            var lists = [[Place]](repeating: [], count: prefixes.count)
            for await (index, places) in group { lists[index] = places }
            return lists.flatMap { $0 }
        }
        var seen = Set(found.map(\.id))
        let extra = closeSpellings(near, to: typed).filter { seen.insert($0.id).inserted }
        return Array((found + extra).prefix(count))
    }

    /// The city in this Mac's time zone's name, if there is one: Melbourne for
    /// Australia/Melbourne.
    nonisolated static func guessPlace() async throws -> Place? {
        let zone = TimeZone.current.identifier
        guard let city = cityName(timeZone: zone) else { return nil }
        return bestGuess(try await searchPlaces(city, count: 10), timeZone: zone)
    }

    // MARK: Reading Open-Meteo (tested)

    /// "Australia/Melbourne" is Melbourne; "Etc/UTC" and "GMT" aren't cities.
    nonisolated static func cityName(timeZone identifier: String) -> String? {
        let parts = identifier.split(separator: "/")
        guard parts.count >= 2, parts[0] != "Etc", let last = parts.last else { return nil }
        return last.replacingOccurrences(of: "_", with: " ")
    }

    /// Lowercase and without accents, for comparing names: "kochi" for "Kōchi".
    nonisolated static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// The three-letter starts to look under when a name isn't found as typed:
    /// its own, and with the second and third or third and fourth letters
    /// swapped. "thirssur" gives "thi", "tih" and "thr".
    nonisolated static func spellingPrefixes(_ typed: String) -> [String] {
        let start = Array(typed.prefix(4))
        var prefixes: [String] = []
        for swap in [nil, 1, 2] as [Int?] {
            var letters = start
            if let swap {
                guard swap + 1 < letters.count else { continue }
                letters.swapAt(swap, swap + 1)
            }
            let prefix = String(letters.prefix(3))
            if prefix.count == 3, !prefixes.contains(prefix) { prefixes.append(prefix) }
        }
        return prefixes
    }

    /// How many letters to add, remove, change or swap to turn one name into the other.
    nonisolated static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { table[i][0] = i }
        for j in 0...b.count { table[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                table[i][j] = min(table[i - 1][j] + 1, table[i][j - 1] + 1, table[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    table[i][j] = min(table[i][j], table[i - 2][j - 2] + 1)
                }
            }
        }
        return table[a.count][b.count]
    }

    /// The places whose names are a slip or two from what was typed, closest
    /// first, then in Open-Meteo's order (biggest first). One slip in a short
    /// name, two from eight letters.
    nonisolated static func closeSpellings(_ places: [Place], to typed: String) -> [Place] {
        let allowed = typed.count >= 8 ? 2 : 1
        var seen = Set<String>()
        return places.enumerated()
            .compactMap { index, place -> (Int, Int, Place)? in
                let distance = editDistance(folded(place.name), typed)
                guard distance <= allowed, seen.insert(place.id).inserted else { return nil }
                return (distance, index, place)
            }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            .map(\.2)
    }

    /// Only a city in the same time zone: a Melbourne in Florida is no guess at all.
    nonisolated static func bestGuess(_ places: [Place], timeZone: String) -> Place? {
        places.first { $0.timeZone == timeZone }
    }

    nonisolated static func parsePlaces(_ data: Data) -> [Place] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { result in
            guard let name = result["name"] as? String,
                  let latitude = (result["latitude"] as? NSNumber)?.doubleValue,
                  let longitude = (result["longitude"] as? NSNumber)?.doubleValue else { return nil }
            var region: [String] = []
            if let state = result["admin1"] as? String, !state.isEmpty, state != name { region.append(state) }
            if let country = result["country"] as? String, !country.isEmpty { region.append(country) }
            return Place(name: name, region: region.joined(separator: ", "), latitude: latitude, longitude: longitude,
                         timeZone: result["timezone"] as? String ?? "")
        }
    }

    nonisolated static func parseForecast(_ data: Data, place: Place, units: Units, fetched: Date) -> Forecast? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let hourly = json["hourly"] as? [String: Any],
              let daily = json["daily"] as? [String: Any] else { return nil }
        let zoneName = json["timezone"] as? String ?? ""
        let zone = TimeZone(identifier: zoneName)
            ?? TimeZone(secondsFromGMT: (json["utc_offset_seconds"] as? NSNumber)?.intValue ?? 0)
            ?? .current

        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        func numbers(_ list: Any?) -> [Double?] { (list as? [Any])?.map(number) ?? [] }
        func strings(_ list: Any?) -> [String] { (list as? [Any])?.map { $0 as? String ?? "" } ?? [] }
        let minutes = DateFormatter()
        minutes.locale = Locale(identifier: "en_US_POSIX")
        minutes.timeZone = zone
        minutes.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let days = DateFormatter()
        days.locale = minutes.locale
        days.timeZone = zone
        days.dateFormat = "yyyy-MM-dd"

        guard let temperature = number(current["temperature_2m"]),
              let code = number(current["weather_code"]) else { return nil }
        let now = Conditions(
            temperature: temperature,
            feelsLike: number(current["apparent_temperature"]) ?? temperature,
            humidity: Int(number(current["relative_humidity_2m"]) ?? 0),
            wind: number(current["wind_speed_10m"]) ?? 0,
            code: Int(code),
            isDay: number(current["is_day"]).map { $0 != 0 } ?? true
        )

        let hourTimes = strings(hourly["time"])
        let hourTemperatures = numbers(hourly["temperature_2m"])
        let hourCodes = numbers(hourly["weather_code"])
        let hourRain = numbers(hourly["precipitation_probability"])
        let hourDay = numbers(hourly["is_day"])
        let hours: [Hour] = hourTimes.indices.compactMap { index in
            guard let time = minutes.date(from: hourTimes[index]),
                  let temperature = hourTemperatures[safe: index] ?? nil,
                  let code = hourCodes[safe: index] ?? nil else { return nil }
            return Hour(time: time, temperature: temperature, code: Int(code),
                        rainChance: (hourRain[safe: index] ?? nil).map { Int($0) },
                        isDay: (hourDay[safe: index] ?? nil).map { $0 != 0 } ?? true)
        }

        let dayDates = strings(daily["time"])
        let dayCodes = numbers(daily["weather_code"])
        let highs = numbers(daily["temperature_2m_max"])
        let lows = numbers(daily["temperature_2m_min"])
        let dayRain = numbers(daily["precipitation_probability_max"])
        let sunrises = strings(daily["sunrise"])
        let sunsets = strings(daily["sunset"])
        let dayList: [Day] = dayDates.indices.compactMap { index in
            guard let date = days.date(from: dayDates[index]),
                  let code = dayCodes[safe: index] ?? nil,
                  let high = highs[safe: index] ?? nil,
                  let low = lows[safe: index] ?? nil else { return nil }
            return Day(date: date, code: Int(code), high: high, low: low,
                       rainChance: (dayRain[safe: index] ?? nil).map { Int($0) },
                       sunrise: sunrises[safe: index].flatMap { minutes.date(from: $0) },
                       sunset: sunsets[safe: index].flatMap { minutes.date(from: $0) })
        }
        guard !dayList.isEmpty else { return nil }
        return Forecast(place: place, units: units, fetched: fetched, timeZone: zone.identifier,
                        now: now, hours: hours, days: dayList)
    }

    // MARK: Words and pictures (tested)

    /// What a WMO weather code means, in a word or two.
    nonisolated static func describe(code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45: return "Fog"
        case 48: return "Freezing fog"
        case 51: return "Light drizzle"
        case 53: return "Drizzle"
        case 55: return "Heavy drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61: return "Light rain"
        case 63: return "Rain"
        case 65: return "Heavy rain"
        case 66, 67: return "Freezing rain"
        case 71: return "Light snow"
        case 73: return "Snow"
        case 75: return "Heavy snow"
        case 77: return "Snow grains"
        case 80: return "Light showers"
        case 81: return "Showers"
        case 82: return "Heavy showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm with hail"
        default: return "Unknown"
        }
    }

    nonisolated static func icon(code: Int, isDay: Bool) -> Lucide {
        switch code {
        case 0: return isDay ? .sun : .moon
        case 1, 2: return isDay ? .cloudSun : .cloudMoon
        case 45, 48: return .cloudFog
        case 51...57: return .cloudDrizzle
        case 61...67, 80...82: return .cloudRain
        case 71...77, 85, 86: return .cloudSnow
        case 95...99: return .cloudLightning
        default: return .cloud
        }
    }

    /// Whole degrees: "23°", "-4°". The unit is whatever the forecast was asked for.
    nonisolated static func degrees(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return "\(rounded == 0 ? 0 : rounded)°"
    }
}

// MARK: - Tray button

/// The weather's picture and the temperature. Rest the pointer on it for the
/// forecast; click to keep the forecast open.
struct WeatherButton: View {
    @ObservedObject var model = WeatherModel.shared
    let menu: () -> NSMenu

    var body: some View {
        let current = model.current
        TrayFlyoutButton(kind: .weather, tooltip: model.summary, menu: menu, width: 54) {
            HStack(spacing: 4) {
                if let current {
                    LucideIcon(WeatherModel.icon(code: current.now.code, isDay: current.now.isDay), size: 16)
                    Text(WeatherModel.degrees(current.now.temperature))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    LucideIcon(.cloudSun, size: 17)
                }
            }
        }
    }
}

// MARK: - Flyout

struct WeatherFlyoutView: View {
    @ObservedObject var model: WeatherModel

    static let width: CGFloat = 300
    static let height: CGFloat = 384

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlyoutHeader(title: model.isChoosingPlace ? "Choose a City" : "Weather", kind: .weather) {
                FlyoutIconButton(icon: model.isChoosingPlace ? .x : .mapPin,
                                 help: model.isChoosingPlace ? "Cancel" : "Choose a city") {
                    model.isChoosingPlace.toggle()
                }
                .foregroundStyle(.secondary)
            }
            Divider().opacity(0.6)

            if model.isChoosingPlace {
                PlaceSearch(model: model)
            } else if let forecast = model.shown {
                ForecastView(forecast: forecast, model: model)
            } else {
                Waiting(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }
}

/// Before there's a forecast to show: getting one, or why not.
private struct Waiting: View {
    @ObservedObject var model: WeatherModel

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            if model.isLoading {
                ProgressView().controlSize(.small)
                Text("Getting the weather…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                LucideIcon(.cloudOff, size: 28)
                    .foregroundStyle(.tertiary)
                Text(model.problem ?? "No forecast yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if model.place == nil {
                    AccentButton(title: "Choose a City") { model.isChoosingPlace = true }
                } else {
                    AccentButton(title: "Try Again") { model.refresh() }
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }
}

private struct ForecastView: View {
    let forecast: WeatherModel.Forecast
    @ObservedObject var model: WeatherModel

    private var zone: TimeZone { TimeZone(identifier: forecast.timeZone) ?? .current }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            now
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 9)
            Divider().opacity(0.6)
            hours
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
            Divider().opacity(0.6)
            days
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            Spacer(minLength: 0)
            Divider().opacity(0.6)
            footer
        }
    }

    // The weather now, where.
    private var now: some View {
        let now = forecast.now
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                LucideIcon(WeatherModel.icon(code: now.code, isDay: now.isDay), size: 36, weight: 1.75)
                Text(WeatherModel.degrees(now.temperature))
                    .font(.system(size: 30, weight: .light))
                    .monospacedDigit()
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(forecast.place.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .help([forecast.place.name, forecast.place.region].filter { !$0.isEmpty }.joined(separator: ", "))
                    Text(WeatherModel.describe(code: now.code))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("Feels like \(WeatherModel.degrees(now.feelsLike))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                Detail(icon: .droplet, text: "\(now.humidity)%", help: "Humidity")
                Detail(icon: .wind, text: "\(Int(now.wind.rounded())) \(forecast.units.mph ? "mph" : "km/h")", help: "Wind")
                if let today = forecast.days.first {
                    if let sunrise = today.sunrise { Detail(icon: .sunrise, text: time(sunrise), help: "Sunrise") }
                    if let sunset = today.sunset { Detail(icon: .sunset, text: time(sunset), help: "Sunset") }
                }
                Spacer(minLength: 0)
            }
        }
    }

    // The next six hours.
    private var hours: some View {
        let upcoming = Array(forecast.hours.filter { $0.time.addingTimeInterval(3600) > Date() }.prefix(6))
        return HStack(spacing: 0) {
            ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, hour in
                VStack(spacing: 4) {
                    Text(index == 0 ? "Now" : hourName(hour.time))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    LucideIcon(WeatherModel.icon(code: hour.code, isDay: hour.isDay), size: 17)
                    Text(WeatherModel.degrees(hour.temperature))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .help(WeatherModel.describe(code: hour.code) + rainWords(hour.rainChance))
                .accessibilityElement(children: .combine)
            }
        }
    }

    // The week: each day's low to high, on one scale for the week.
    private var days: some View {
        let lowest = forecast.days.map(\.low).min() ?? 0
        let highest = forecast.days.map(\.high).max() ?? 1
        return VStack(spacing: 0) {
            ForEach(Array(forecast.days.enumerated()), id: \.element.id) { index, day in
                HStack(spacing: 8) {
                    Text(index == 0 ? "Today" : dayName(day.date))
                        .font(.system(size: 12))
                        .frame(width: 44, alignment: .leading)
                    LucideIcon(WeatherModel.icon(code: day.code, isDay: true), size: 15)
                        .frame(width: 18)
                    Text(rainFigure(day.rainChance))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .leading)
                    Text(WeatherModel.degrees(day.low))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 32, alignment: .trailing)
                    RangeBar(low: day.low, high: day.high, lowest: lowest, highest: highest)
                    Text(WeatherModel.degrees(day.high))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .frame(width: 32, alignment: .leading)
                }
                .frame(height: 25)
                .help(WeatherModel.describe(code: day.code) + rainWords(day.rainChance))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(index == 0 ? "Today" : dayName(day.date, long: true))
                .accessibilityValue("\(WeatherModel.describe(code: day.code)), \(WeatherModel.degrees(day.low)) to \(WeatherModel.degrees(day.high))\(rainWords(day.rainChance))")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text("Updated \(time(forecast.fetched, here: true))")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .help(model.problem ?? "Updates every half hour")
            if model.problem != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.secondary)
                    .help(model.problem ?? "")
            }
            Spacer(minLength: 8)
            Link(destination: URL(string: "https://open-meteo.com/")!) {
                Text("Weather data by Open-Meteo.com")
                    .font(.system(size: 10.5))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(Color.accentColor)
            .help("Open-Meteo's forecasts, under CC BY 4.0")
        }
        .font(.system(size: 10.5))
        .padding(.horizontal, 14)
        .frame(height: 28)
    }

    // MARK: Formatting, at the place

    private func formatter(_ template: String, zone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = zone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private func hourName(_ date: Date) -> String { formatter("j", zone: zone).string(from: date) }

    private func dayName(_ date: Date, long: Bool = false) -> String {
        formatter(long ? "EEEE" : "EEE", zone: zone).string(from: date)
    }

    /// A time at the place, or here for when it was updated.
    private func time(_ date: Date, here: Bool = false) -> String {
        formatter("jmm", zone: here ? .current : zone).string(from: date)
    }

    /// Only a chance worth mentioning: 20% or more.
    private func rainFigure(_ chance: Int?) -> String {
        guard let chance, chance >= 20 else { return "" }
        return "\(chance)%"
    }

    private func rainWords(_ chance: Int?) -> String {
        guard let chance, chance > 0 else { return "" }
        return ", \(chance)% chance of rain"
    }
}

private struct Detail: View {
    let icon: Lucide
    let text: String
    let help: String

    var body: some View {
        HStack(spacing: 3) {
            LucideIcon(icon, size: 12)
                .foregroundStyle(.secondary)
            Text(text)
                .monospacedDigit()
        }
        .font(.system(size: 11))
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
        .accessibilityValue(text)
    }
}

/// A day's low to high, placed on the week's range.
private struct RangeBar: View {
    let low: Double
    let high: Double
    let lowest: Double
    let highest: Double

    var body: some View {
        GeometryReader { geometry in
            let span = max(highest - lowest, 1)
            let start = (low - lowest) / span * geometry.size.width
            let length = max((high - low) / span * geometry.size.width, 4)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(Color.accentColor)
                    .frame(width: length)
                    .offset(x: min(start, geometry.size.width - length))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Type a city; pick from what Open-Meteo finds.
private struct PlaceSearch: View {
    @ObservedObject var model: WeatherModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("City", text: $model.search)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
                .focused($focused)
                .onAppear { focused = true }
                .onSubmit { if let first = model.matches.first { model.choose(first) } }
                .padding(.bottom, 4)

            if model.matches.isEmpty {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
            }
            ForEach(model.matches) { place in
                PlaceRow(place: place) { model.choose(place) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    private var status: String {
        let text = model.search.trimmingCharacters(in: .whitespaces)
        if text.count < 2 { return "Type a city, such as Geelong." }
        if model.isSearching { return "Searching…" }
        if model.searchFailed { return "Can't search right now. Check you're online." }
        return "No city by that name."
    }
}

private struct PlaceRow: View {
    let place: WeatherModel.Place
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name)
                    .font(.system(size: 12.5, weight: .medium))
                if !place.region.isEmpty {
                    Text(place.region)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.08 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
