import AppKit
import SwiftUI

// MARK: - Model

struct Stopwatch: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// Time counted before the current run.
    var accumulated: TimeInterval = 0
    /// Set while running. Times are worked out from dates, so stopwatches keep
    /// counting while the Mac sleeps or Spacebar restarts.
    var runningSince: Date?
    var started = Date()

    var isRunning: Bool { runningSince != nil }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        accumulated + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
}

struct StopwatchRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    let name: String
    let duration: TimeInterval
    let started: Date
    let finished: Date
}

@MainActor
final class StopwatchModel: ObservableObject {
    static let shared = StopwatchModel()

    @Published private(set) var watches: [Stopwatch] = []
    @Published private(set) var history: [StopwatchRecord] = []

    private static let watchesKey = "stopwatches"
    private static let historyKey = "stopwatchHistory"
    private static let historyLimit = 200

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.watchesKey),
           let saved = try? JSONDecoder().decode([Stopwatch].self, from: data) {
            watches = saved
        }
        if let data = defaults.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([StopwatchRecord].self, from: data) {
            history = saved
        }
    }

    var runningCount: Int { watches.filter(\.isRunning).count }

    /// Starts a new stopwatch straight away.
    func add(named name: String? = nil) {
        var watch = Stopwatch(name: name ?? nextName())
        watch.runningSince = Date()
        watches.append(watch)
        save()
    }

    /// Pauses a running stopwatch, or carries on with a paused one.
    func toggle(_ id: UUID) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        if let since = watches[index].runningSince {
            watches[index].accumulated += max(0, Date().timeIntervalSince(since))
            watches[index].runningSince = nil
        } else {
            watches[index].runningSince = Date()
        }
        save()
    }

    /// Back to zero, without saving to history.
    func reset(_ id: UUID) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        watches[index].accumulated = 0
        watches[index].started = Date()
        if watches[index].isRunning { watches[index].runningSince = Date() }
        save()
    }

    /// Stops it for good and saves it to history.
    func finish(_ id: UUID) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        let watch = watches.remove(at: index)
        let duration = watch.elapsed()
        if duration >= 0.1 {
            history.insert(StopwatchRecord(name: watch.name, duration: duration, started: watch.started, finished: Date()), at: 0)
            if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        }
        save()
    }

    func discard(_ id: UUID) {
        watches.removeAll { $0.id == id }
        save()
    }

    func rename(_ id: UUID, to name: String) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        watches[index].name = name
        save()
    }

    func deleteRecord(_ id: UUID) {
        history.removeAll { $0.id == id }
        save()
    }

    func clearHistory() {
        history.removeAll()
        save()
    }

    private func nextName() -> String {
        let used = Set(watches.map(\.name))
        var number = 1
        while used.contains("Stopwatch \(number)") { number += 1 }
        return "Stopwatch \(number)"
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(try? JSONEncoder().encode(watches), forKey: Self.watchesKey)
        defaults.set(try? JSONEncoder().encode(history), forKey: Self.historyKey)
    }

    /// 05:07.3 under an hour, 1:05:07.3 after.
    static func format(_ interval: TimeInterval) -> String {
        let total = max(0, interval)
        let seconds = Int(total)
        let tenths = Int((total * 10).rounded(.down)) % 10
        let hours = seconds / 3600, minutes = seconds / 60 % 60, secs = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d.%d", hours, minutes, secs, tenths)
            : String(format: "%02d:%02d.%d", minutes, secs, tenths)
    }
}

// MARK: - Views

struct StopwatchFlyoutView: View {
    @ObservedObject var model: StopwatchModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Stopwatches")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                FlyoutIconButton(icon: .plus, help: "Start a new stopwatch") { model.add() }
                FlyoutPinButton(kind: .stopwatch)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)

            Divider().opacity(0.6)

            if model.watches.isEmpty {
                VStack(spacing: 10) {
                    Text("No stopwatches running")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button { model.add() } label: {
                        Label("Start a Stopwatch", systemImage: "play.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Capsule().fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 110)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(model.watches) { watch in
                            StopwatchRow(watch: watch, model: model)
                        }
                    }
                    .padding(6)
                }
                // Room for three before it scrolls; history gets the rest.
                .frame(height: min(CGFloat(model.watches.count) * 60 + 12, 192))
            }

            Divider().opacity(0.6)
            history
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("History")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.history.isEmpty {
                    FlyoutIconButton(icon: .trash2, help: "Clear history", action: model.clearHistory)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(height: 30)

            if model.history.isEmpty {
                Text("Finished stopwatches are saved here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.history) { record in
                            StopwatchHistoryRow(record: record, model: model)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct StopwatchRow: View {
    let watch: Stopwatch
    @ObservedObject var model: StopwatchModel

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Name", text: Binding(get: { watch.name }, set: { model.rename(watch.id, to: $0) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if watch.isRunning {
                    TimelineView(.periodic(from: .now, by: 0.1)) { context in
                        time(watch.elapsed(at: context.date))
                    }
                } else {
                    time(watch.elapsed())
                }
            }
            Spacer(minLength: 4)
            RoundButton(
                icon: watch.isRunning ? .pause : .play,
                help: watch.isRunning ? "Pause" : "Carry on",
                filled: !watch.isRunning
            ) { model.toggle(watch.id) }
            RoundButton(icon: .square, help: "Finish and save to history") { model.finish(watch.id) }
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .contextMenu {
            Button(watch.isRunning ? "Pause" : "Carry On") { model.toggle(watch.id) }
            Button("Reset to Zero") { model.reset(watch.id) }
            Button("Finish and Save to History") { model.finish(watch.id) }
            Button("Copy Time") { copy(StopwatchModel.format(watch.elapsed())) }
            Divider()
            Button("Delete Without Saving") { model.discard(watch.id) }
        }
    }

    private func time(_ interval: TimeInterval) -> some View {
        Text(StopwatchModel.format(interval))
            .font(.system(size: 22, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(watch.isRunning ? Color.primary : Color.secondary)
            .lineLimit(1)
    }
}

private struct StopwatchHistoryRow: View {
    let record: StopwatchRecord
    @ObservedObject var model: StopwatchModel
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(record.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Text(when)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(StopwatchModel.format(record.duration))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button("Start Again") { model.add(named: record.name) }
            Button("Copy Time") { copy(StopwatchModel.format(record.duration)) }
            Divider()
            Button("Delete") { model.deleteRecord(record.id) }
        }
    }

    /// "8 Dec, 9:14 am – 9:32 am"
    private var when: String {
        let start = record.started.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        let calendar = Calendar.current
        let end = calendar.isDate(record.started, inSameDayAs: record.finished)
            ? record.finished.formatted(date: .omitted, time: .shortened)
            : record.finished.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        return "\(start) – \(end)"
    }
}

/// A round button: filled with the accent color, or a plain grey circle.
struct RoundButton: View {
    let icon: Lucide
    let help: String
    var filled = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            LucideIcon(icon, size: 12, filled: true)
                .foregroundStyle(filled ? Color.white : Color.primary)
                .frame(width: 30, height: 30)
                .background(
                    Circle().fill(filled
                        ? Color.accentColor.opacity(hover ? 0.85 : 1)
                        : Color.primary.opacity(hover ? 0.16 : 0.09))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
