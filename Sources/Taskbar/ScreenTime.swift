import AppKit
import IOKit.pwr_mgt
import SwiftUI

// MARK: - Model

/// How long each app has been in front, day by day, and how long you've been
/// at the Mac this time (the session). It counts the app in front while you're
/// at the Mac: not while the screen is locked or asleep, and not after five
/// minutes without a key press or mouse move (unless something like a video is
/// keeping the screen on). It only counts while Spacebar runs.
///
/// The last five weeks are saved every 30 seconds (screen-time.json). Older
/// days, kept for two years for the weekly and yearly figures, move to
/// screen-time-archive.json, written about once a day.
@MainActor
final class ScreenTimeModel: ObservableObject {
    static let shared = ScreenTimeModel()

    struct Saved: Codable {
        /// "2026-12-08" → bundle ID → seconds.
        var days: [String: [String: Double]] = [:]
        var names: [String: String] = [:]
    }

    @Published private(set) var saved = Saved()
    /// Bumped every 30 seconds, so open views pick up the time running now.
    @Published private(set) var tick = 0
    /// When you sat down at the Mac this time: when it last woke or unlocked, or
    /// you came back after five minutes away. Nil while you're away.
    @Published private(set) var sessionStart: Date?

    private var current: (bundleID: String, since: Date)?
    private var isAway = false
    private var isIdle = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// The day before which `saved.days` are in the archive file, when it was last written.
    private var archivedBefore: String?
    nonisolated static let idleLimit: TimeInterval = 5 * 60
    /// Saved every 30 seconds.
    private static let recentDays = 35
    /// Two years, for this year and last.
    private static let keepDays = 731
    /// [start, last seen] as seconds since 1970, so restarting Spacebar carries on the session.
    private static let sessionKey = "screenTimeSession"

    static var file: URL {
        AppSupport.folder.appendingPathComponent("screen-time.json")
    }

    static var archiveFile: URL {
        AppSupport.folder.appendingPathComponent("screen-time-archive.json")
    }

    private init() {
        func read(_ url: URL) -> Saved? {
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        }
        let archive = read(Self.archiveFile) ?? Saved()
        var saved = read(Self.file) ?? Saved()
        saved.days.merge(archive.days) { recent, _ in recent }
        saved.names.merge(archive.names) { recent, _ in recent }
        self.saved = saved
    }

    func start() {
        guard timer == nil else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let away: [Notification.Name] = [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                                         NSWorkspace.sessionDidResignActiveNotification]
        let back: [Notification.Name] = [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
                                         NSWorkspace.sessionDidBecomeActiveNotification]
        for name in away {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ScreenTimeModel.shared.setAway(true) }
            })
        }
        for name in back {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ScreenTimeModel.shared.setAway(false) }
            })
        }
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScreenTimeModel.shared.frontAppChanged() }
        })
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScreenTimeModel.shared.setAway(true) }
        })
        observers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScreenTimeModel.shared.setAway(false) }
        })

        let timer = Timer(timeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { ScreenTimeModel.shared.check() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        sessionStart = Self.resumedSession(UserDefaults.standard.array(forKey: Self.sessionKey) as? [Double], now: Date())
        saveSession()
        frontAppChanged()
    }

    func stop() {
        guard timer != nil else { return }
        closeCurrent(at: Date())
        save()
        timer?.invalidate()
        timer = nil
        sessionStart = nil
        observers.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
            DistributedNotificationCenter.default().removeObserver($0)
        }
        observers.removeAll()
    }

    /// Saves the time running now, for quitting.
    func flush() {
        guard let current else { return }
        closeCurrent(at: Date())
        self.current = (current.bundleID, Date())
        save()
    }

    // MARK: Counting

    private func frontAppChanged() {
        closeCurrent(at: Date())
        guard !isAway, !isIdle, let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular, let bundleID = app.bundleIdentifier,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        if let name = app.localizedName, saved.names[bundleID] != name { saved.names[bundleID] = name }
        current = (bundleID, Date())
    }

    private func setAway(_ away: Bool) {
        guard away != isAway else { return }
        isAway = away
        if away {
            closeCurrent(at: Date())
            save()
            endSession()
        } else {
            isIdle = false
            sessionStart = Date()
            saveSession()
            frontAppChanged()
        }
    }

    private func endSession() {
        sessionStart = nil
        UserDefaults.standard.removeObject(forKey: Self.sessionKey)
    }

    private func saveSession() {
        guard let sessionStart else { return }
        UserDefaults.standard.set([sessionStart.timeIntervalSince1970, Date().timeIntervalSince1970], forKey: Self.sessionKey)
    }

    /// The session to carry on after Spacebar starts again: the saved one if you
    /// were last seen less than five minutes ago, or else a new one now.
    nonisolated static func resumedSession(_ saved: [Double]?, now: Date) -> Date {
        guard let saved, saved.count == 2 else { return now }
        let start = Date(timeIntervalSince1970: saved[0]), seen = Date(timeIntervalSince1970: saved[1])
        guard start <= seen, seen <= now, now.timeIntervalSince(seen) < idleLimit else { return now }
        return start
    }

    /// How long the session has run.
    func sessionLength(at now: Date = Date()) -> TimeInterval {
        sessionStart.map { max(0, now.timeIntervalSince($0)) } ?? 0
    }

    /// Every 30 seconds: stop counting when you've stepped away, and save.
    private func check() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let nowIdle = idle > Self.idleLimit && !Self.screenKeptOnByOthers()
        if nowIdle, !isIdle {
            isIdle = true
            // Count up to the last time you touched anything.
            closeCurrent(at: Date().addingTimeInterval(-idle))
            endSession()
        } else if !nowIdle, isIdle {
            isIdle = false
            if !isAway { sessionStart = Date() }
            frontAppChanged()
        } else if current != nil {
            flush()
        }
        saveSession()
        tick += 1
        prune()
    }

    private func closeCurrent(at end: Date) {
        guard let current else { return }
        self.current = nil
        for (day, seconds) in Self.split(from: current.since, to: end) where seconds > 0 {
            saved.days[day, default: [:]][current.bundleID, default: 0] += seconds
        }
    }

    /// Splits a stretch of time at midnight: the seconds that fall on each day.
    nonisolated static func split(from start: Date, to end: Date, calendar: Calendar = .current) -> [(day: String, seconds: TimeInterval)] {
        guard end > start else { return [] }
        var parts: [(String, TimeInterval)] = []
        var from = start
        while from < end {
            let nextDay = calendar.startOfDay(for: from).addingTimeInterval(86_400 + 3600)   // past DST changes
            let midnight = calendar.startOfDay(for: nextDay)
            let to = min(end, midnight)
            parts.append((dayKey(from, calendar: calendar), to.timeIntervalSince(from)))
            from = to
        }
        return parts
    }

    nonisolated static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Whether another app (a video, a presentation) is holding the screen on.
    private static func screenKeptOnByOthers() -> Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byProcess = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let types: Set<String> = [kIOPMAssertionTypePreventUserIdleDisplaySleep, "NoDisplaySleepAssertion"]
        return byProcess.contains { pid, assertions in
            pid.int32Value != me && assertions.contains { types.contains($0["AssertType"] as? String ?? "") }
        }
    }

    /// Drops days past two years, and once a day moves the days older than
    /// five weeks to the archive file.
    private func prune() {
        if saved.days.count > Self.keepDays {
            let keep = Set(saved.days.keys.sorted().suffix(Self.keepDays))
            saved.days = saved.days.filter { keep.contains($0.key) }
            archivedBefore = nil
        }
        let cutoff = Self.recentCutoff()
        if archivedBefore != cutoff {
            saveArchive()
            archivedBefore = cutoff
        }
    }

    /// The first day saved every 30 seconds.
    private static func recentCutoff(now: Date = Date()) -> String {
        let calendar = Calendar.current
        return dayKey(calendar.date(byAdding: .day, value: -recentDays, to: now) ?? now, calendar: calendar)
    }

    /// Days on or after `cutoff`, and those before it.
    nonisolated static func partition(_ days: [String: [String: Double]], at cutoff: String)
        -> (recent: [String: [String: Double]], older: [String: [String: Double]]) {
        (days.filter { $0.key >= cutoff }, days.filter { $0.key < cutoff })
    }

    private func save() {
        write(Saved(days: Self.partition(saved.days, at: Self.recentCutoff()).recent, names: saved.names), to: Self.file)
    }

    private func saveArchive() {
        write(Saved(days: Self.partition(saved.days, at: Self.recentCutoff()).older), to: Self.archiveFile)
    }

    private func write(_ saved: Saved, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: url, options: .atomic)
        } catch {
            TaskbarLog.write("Screen time couldn't be saved: \(error.localizedDescription)")
        }
    }

    func clearAll() {
        saved.days = [:]
        if let current { self.current = (current.bundleID, Date()) }
        save()
        saveArchive()
    }

    // MARK: Reading

    /// Seconds per app over some days, most first, with the time running now.
    /// Apps with less than half a minute in all are left out.
    func apps(on days: [String]) -> [(bundleID: String, seconds: TimeInterval)] {
        let wanted = Set(days)
        var seconds = Self.sum(saved.days, on: days)
        if let current {
            for part in Self.split(from: current.since, to: Date()) where wanted.contains(part.day) {
                seconds[current.bundleID, default: 0] += part.seconds
            }
        }
        return seconds.map { ($0.key, $0.value) }.filter { $0.1 >= 30 }.sorted { $0.1 > $1.1 }
    }

    func total(on days: [String]) -> TimeInterval {
        apps(on: days).reduce(0) { $0 + $1.seconds }
    }

    /// The first day with any time counted, for daily averages that don't count
    /// days from before Spacebar was counting.
    var firstDay: String? {
        saved.days.keys.min() ?? current.map { Self.dayKey($0.since) }
    }

    // MARK: Days, weeks and years (tested)

    /// Each app's seconds over these days.
    nonisolated static func sum(_ days: [String: [String: Double]], on keys: [String]) -> [String: Double] {
        var seconds: [String: Double] = [:]
        for key in keys {
            for (app, value) in days[key] ?? [:] { seconds[app, default: 0] += value }
        }
        return seconds
    }

    /// The days from one date to another, both included, as day keys.
    nonisolated static func dayKeys(from start: Date, through end: Date, calendar: Calendar = .current) -> [String] {
        var keys: [String] = []
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while day <= last {
            keys.append(dayKey(day, calendar: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return keys
    }

    /// The first days of the last `count` weeks, oldest first, the last being the
    /// week `date` is in. Weeks start on the day Language & Region says.
    nonisolated static func weekStarts(count: Int, through date: Date, calendar: Calendar = .current) -> [Date] {
        guard let this = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return [] }
        return (0..<count).reversed().compactMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: this) }
    }

    /// The first days of the twelve months of `date`'s year.
    nonisolated static func monthStarts(ofYearOf date: Date, calendar: Calendar = .current) -> [Date] {
        guard let year = calendar.dateInterval(of: .year, for: date)?.start else { return [] }
        return (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: year) }
    }

    /// The days of the week or month starting on `start`, up to today.
    nonisolated static func days(of component: Calendar.Component, from start: Date, upTo today: Date,
                                 calendar: Calendar = .current) -> [String] {
        guard let interval = calendar.dateInterval(of: component, for: start), interval.start <= today else { return [] }
        let last = min(interval.end.addingTimeInterval(-1), today)
        return dayKeys(from: interval.start, through: last, calendar: calendar)
    }

    /// A day's average over these days, not counting days before `firstDay`.
    nonisolated static func dailyAverage(_ total: TimeInterval, over days: [String], firstDay: String?) -> TimeInterval {
        let counted = days.filter { $0 >= (firstDay ?? "") }.count
        return counted > 0 ? total / Double(counted) : 0
    }

    /// A total, for the flyout: as `formatDuration` until a hundred hours, then
    /// just the hours, "1,311 h", as minutes no longer matter.
    nonisolated static func total(_ seconds: TimeInterval) -> String {
        let hours = Int(max(0, seconds).rounded()) / 3600
        return hours >= 100 ? "\(hours.formatted()) h" : formatDuration(seconds)
    }

    /// Short enough for the tray: "0m", "45m", "1h 5m", "12h".
    nonisolated static func compact(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds)) / 60
        let hours = minutes / 60
        if hours == 0 { return "\(minutes)m" }
        if hours >= 10 || minutes % 60 == 0 { return "\(hours)h" }
        return "\(hours)h \(minutes % 60)m"
    }

    func name(of bundleID: String) -> String {
        if let name = saved.names[bundleID] { return name }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(appDisplayName) ?? bundleID
    }

    func icon(of bundleID: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { return IconCache.icon(for: url) }
        return NSWorkspace.shared.icon(for: .application)
    }
}

// MARK: - View

/// The tray button: how long you've been at the Mac this session.
struct ScreenTimeButton: View {
    @ObservedObject var model = ScreenTimeModel.shared
    let menu: () -> NSMenu

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let length = model.sessionLength(at: context.date)
            TrayFlyoutButton(kind: .screenTime, tooltip: tooltip(length), menu: menu, width: nil) {
                if model.sessionStart == nil {
                    // Away, so not counting.
                    LucideIcon(.chartNoAxesColumn, size: 17)
                } else {
                    Text(ScreenTimeModel.compact(length))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }

    private func tooltip(_ length: TimeInterval) -> String {
        model.sessionStart == nil ? "Screen Time" : "Screen Time: \(formatDuration(length)) this session"
    }
}

struct ScreenTimeFlyoutView: View {
    @ObservedObject var model: ScreenTimeModel
    @State private var period = Period.day
    @State private var day = ScreenTimeModel.dayKey(Date())
    /// The week on show, by its first day; nil for this week.
    @State private var week: Date?
    /// The month on show; nil for the whole year.
    @State private var month: Date?

    static let width: CGFloat = 300
    static let height: CGFloat = 500

    init(model: ScreenTimeModel, period: Period = .day) {
        self.model = model
        _period = State(initialValue: period)
    }

    enum Period: String, CaseIterable, Identifiable {
        case day = "Day", week = "Week", year = "Year"
        var id: Self { self }
    }

    struct Bar: Identifiable {
        let id: String
        let label: String
        /// What the bar is and its time, for the tooltip and VoiceOver.
        let help: String
        let seconds: TimeInterval
        let isSelected: Bool
        let select: () -> Void
    }

    /// What's on show: its name, its days, and the bars to choose from.
    private struct Shown {
        var title: String
        var days: [String]
        var bars: [Bar]
        var showsAverage: Bool
    }

    var body: some View {
        let _ = model.tick
        let now = Date()
        let shown = self.shown(now: now)
        let apps = model.apps(on: shown.days)
        let total = apps.reduce(0) { $0 + $1.seconds }
        let session = model.sessionLength(at: now)

        VStack(alignment: .leading, spacing: 0) {
            FlyoutHeader(title: "Screen Time", kind: .screenTime)
            Divider().opacity(0.6)

            Picker("Period", selection: $period) {
                ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.top, 10)

            // The headline: the total on show, and beside it the daily average,
            // or today's session.
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(shown.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(total > 0 ? ScreenTimeModel.total(total) : "No time yet")
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                if shown.showsAverage, total > 0 {
                    SideFigure(label: "Daily average",
                               value: formatDuration(ScreenTimeModel.dailyAverage(total, over: shown.days, firstDay: model.firstDay)))
                } else if !shown.showsAverage, day == ScreenTimeModel.dayKey(now), model.sessionStart != nil {
                    SideFigure(label: "This session", value: formatDuration(session))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            PeriodBars(bars: shown.bars)
                .frame(height: 92)
                .padding(.horizontal, 14)
                .padding(.top, 8)

            Divider().opacity(0.6).padding(.top, 8)

            if apps.isEmpty {
                Text("Apps you use show up here, with how long each was in front.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(apps, id: \.bundleID) { app in
                            ScreenTimeRow(name: model.name(of: app.bundleID), icon: model.icon(of: app.bundleID),
                                          seconds: app.seconds, share: app.seconds / (apps.first?.seconds ?? 1))
                        }
                    }
                    .padding(6)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }

    private func shown(now: Date) -> Shown {
        let calendar = Calendar.current
        switch period {
        case .day:
            let today = calendar.startOfDay(for: now)
            let dates = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
            let bars = dates.map { date -> Bar in
                let key = ScreenTimeModel.dayKey(date)
                let seconds = model.total(on: [key])
                return Bar(id: key, label: date.formatted(.dateTime.weekday(.narrow)),
                           help: "\(date.formatted(.dateTime.weekday(.wide).day().month(.wide))): \(formatDuration(seconds))",
                           seconds: seconds, isSelected: key == day, select: { day = key })
            }
            let date = dates.first { ScreenTimeModel.dayKey($0) == day } ?? today
            let title = calendar.isDateInToday(date) ? "Today"
                : calendar.isDateInYesterday(date) ? "Yesterday"
                : date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return Shown(title: title, days: [day], bars: bars, showsAverage: false)

        case .week:
            let starts = ScreenTimeModel.weekStarts(count: 8, through: now, calendar: calendar)
            let chosen = week.flatMap { week in starts.first { $0 == week } } ?? starts.last ?? now
            let bars = starts.map { start -> Bar in
                let seconds = model.total(on: ScreenTimeModel.days(of: .weekOfYear, from: start, upTo: now, calendar: calendar))
                return Bar(id: ScreenTimeModel.dayKey(start), label: start.formatted(.dateTime.day().month(.defaultDigits)),
                           help: "\(weekName(start, now: now, calendar: calendar)): \(ScreenTimeModel.total(seconds))",
                           seconds: seconds, isSelected: start == chosen,
                           select: { week = start == starts.last ? nil : start })
            }
            return Shown(title: weekName(chosen, now: now, calendar: calendar),
                         days: ScreenTimeModel.days(of: .weekOfYear, from: chosen, upTo: now, calendar: calendar),
                         bars: bars, showsAverage: true)

        case .year:
            let months = ScreenTimeModel.monthStarts(ofYearOf: now, calendar: calendar)
            let bars = months.map { start -> Bar in
                let seconds = model.total(on: ScreenTimeModel.days(of: .month, from: start, upTo: now, calendar: calendar))
                return Bar(id: ScreenTimeModel.dayKey(start), label: start.formatted(.dateTime.month(.narrow)),
                           help: "\(start.formatted(.dateTime.month(.wide).year())): \(ScreenTimeModel.total(seconds))",
                           seconds: seconds, isSelected: month == nil || month == start,
                           // A month, or the whole year again.
                           select: { month = month == start ? nil : start })
            }
            if let month {
                return Shown(title: month.formatted(.dateTime.month(.wide).year()),
                             days: ScreenTimeModel.days(of: .month, from: month, upTo: now, calendar: calendar),
                             bars: bars, showsAverage: true)
            }
            return Shown(title: "This year, \(now.formatted(.dateTime.year()))",
                         days: ScreenTimeModel.days(of: .year, from: now, upTo: now, calendar: calendar),
                         bars: bars, showsAverage: true)
        }
    }

    /// "This week", "Last week" or "24 Nov – 30 Nov".
    private func weekName(_ start: Date, now: Date, calendar: Calendar) -> String {
        let this = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        if start == this { return "This week" }
        if let this, let last = calendar.date(byAdding: .weekOfYear, value: -1, to: this), start == last { return "Last week" }
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        return "\(start.formatted(.dateTime.day().month())) – \(end.formatted(.dateTime.day().month()))"
    }
}

/// A small figure beside the headline.
private struct SideFigure: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.bottom, 3)
        .accessibilityElement(children: .combine)
    }
}

/// Thin bars on a faint baseline, one per day, week or month. Those on show are solid.
private struct PeriodBars: View {
    let bars: [ScreenTimeFlyoutView.Bar]

    var body: some View {
        let most = max(bars.map(\.seconds).max() ?? 0, 3600)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(bars) { bar in
                VStack(spacing: 4) {
                    GeometryReader { proxy in
                        let height = bar.seconds > 0 ? max(3, proxy.size.height * bar.seconds / most) : 0
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)
                                .fill(Color.accentColor.opacity(bar.isSelected ? 1 : 0.35))
                                .frame(width: min(22, proxy.size.width), height: height)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Rectangle()
                        .fill(Color.primary.opacity(0.15))
                        .frame(height: 1)
                    Text(bar.label)
                        .font(.system(size: 10, weight: bar.isSelected ? .semibold : .regular))
                        .foregroundStyle(bar.isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: bar.select)
                .help(bar.help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bar.help)
                .accessibilityAddTraits(bar.isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

private struct ScreenTimeRow: View {
    let name: String
    let icon: NSImage
    let seconds: TimeInterval
    /// Of the day's biggest, for the bar's length.
    let share: Double

    var body: some View {
        HStack(spacing: 9) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(ScreenTimeModel.total(seconds))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                GeometryReader { proxy in
                    Capsule()
                        .fill(Color.accentColor.opacity(0.8))
                        .frame(width: max(4, proxy.size.width * share), height: 4)
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(ScreenTimeModel.total(seconds))")
    }
}
