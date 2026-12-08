import AppKit
import SwiftUI

// MARK: - Model

/// A countdown timer and a Pomodoro timer. Both work from dates, so they keep
/// time while the Mac sleeps or Spacebar restarts.
@MainActor
final class CountdownModel: ObservableObject {
    static let shared = CountdownModel()

    enum Mode: String, Codable { case timer, pomodoro }

    enum Phase: String, Codable {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: return "Focus"
            case .shortBreak: return "Short Break"
            case .longBreak: return "Long Break"
            }
        }

        var color: Color {
            self == .focus ? Color(nsColor: .systemRed) : Color(nsColor: .systemGreen)
        }
    }

    /// A run of time: counting down (endsAt), paused (remaining), or not started.
    struct Run: Codable, Equatable {
        var length: TimeInterval
        var endsAt: Date?
        var remaining: TimeInterval

        init(length: TimeInterval) {
            self.length = length
            remaining = length
        }

        var isRunning: Bool { endsAt != nil }
        var isStarted: Bool { endsAt != nil || remaining < length }

        func left(at now: Date = Date()) -> TimeInterval {
            endsAt.map { max(0, $0.timeIntervalSince(now)) } ?? remaining
        }

        func progress(at now: Date = Date()) -> Double {
            length > 0 ? 1 - left(at: now) / length : 0
        }

        mutating func start() { if endsAt == nil { endsAt = Date().addingTimeInterval(remaining) } }
        mutating func pause() {
            if let endsAt { remaining = max(0, endsAt.timeIntervalSinceNow) }
            endsAt = nil
        }
    }

    struct Pomodoro: Codable, Equatable {
        var phase: Phase = .focus
        var run: Run
        /// Focus rounds finished since the last long break.
        var rounds = 0
    }

    struct Settings: Codable, Equatable {
        var focusMinutes = 25
        var shortBreakMinutes = 5
        var longBreakMinutes = 15
        var roundsBeforeLongBreak = 4
        var startsNextAutomatically = false

        func minutes(for phase: Phase) -> Int {
            switch phase {
            case .focus: return focusMinutes
            case .shortBreak: return shortBreakMinutes
            case .longBreak: return longBreakMinutes
            }
        }
    }

    @Published var mode: Mode = .timer { didSet { save() } }
    /// The countdown; nil until one is started.
    @Published private(set) var timer: Run?
    /// The length picked for the next countdown.
    @Published var timerLength: TimeInterval = 5 * 60 { didSet { save() } }
    @Published private(set) var pomodoro: Pomodoro
    @Published var settings = Settings() {
        didSet {
            // Not started yet: take the new length straight away.
            if !pomodoro.run.isStarted {
                pomodoro.run = Run(length: length(of: pomodoro.phase))
            }
            save()
        }
    }
    /// Shown at the top of the flyout when something finishes.
    @Published var message: String?

    private var wakeUp: Timer?
    private static let key = "countdown"

    private struct Saved: Codable {
        var mode: Mode
        var timer: Run?
        var timerLength: TimeInterval
        var pomodoro: Pomodoro
        var settings: Settings
    }

    private init() {
        pomodoro = Pomodoro(run: Run(length: 25 * 60))
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            mode = saved.mode
            timer = saved.timer
            timerLength = saved.timerLength
            pomodoro = saved.pomodoro
            settings = saved.settings
        }
        schedule()
    }

    private func length(of phase: Phase) -> TimeInterval { TimeInterval(settings.minutes(for: phase) * 60) }

    // MARK: Countdown

    func startTimer(length: TimeInterval? = nil) {
        if let length { timerLength = length }
        var run = Run(length: timerLength)
        run.start()
        timer = run
        message = nil
        changed()
    }

    func toggleTimer() {
        guard var run = timer else { return startTimer() }
        if run.isRunning { run.pause() } else { run.start() }
        timer = run
        changed()
    }

    func addMinute() {
        guard var run = timer else { return }
        run.length += 60
        if let endsAt = run.endsAt { run.endsAt = endsAt.addingTimeInterval(60) } else { run.remaining += 60 }
        timer = run
        changed()
    }

    func cancelTimer() {
        timer = nil
        changed()
    }

    // MARK: Pomodoro

    func togglePomodoro() {
        if pomodoro.run.isRunning { pomodoro.run.pause() } else { pomodoro.run.start() }
        message = nil
        changed()
    }

    /// On to the next phase now.
    func skipPhase() {
        advance(finished: false)
        changed()
    }

    func resetPomodoro() {
        pomodoro = Pomodoro(run: Run(length: length(of: .focus)))
        message = nil
        changed()
    }

    private func advance(finished: Bool) {
        let wasRunning = pomodoro.run.isRunning
        var next: Phase
        if pomodoro.phase == .focus {
            pomodoro.rounds += 1
            next = pomodoro.rounds >= settings.roundsBeforeLongBreak ? .longBreak : .shortBreak
        } else {
            if pomodoro.phase == .longBreak { pomodoro.rounds = 0 }
            next = .focus
        }
        pomodoro.phase = next
        pomodoro.run = Run(length: length(of: next))
        if finished ? settings.startsNextAutomatically : wasRunning { pomodoro.run.start() }
    }

    // MARK: Finishing

    /// The tray's badge: minutes left on whichever ends first.
    var nextEnd: (left: TimeInterval, color: Color)? {
        var candidates: [(TimeInterval, Color)] = []
        if let timer, timer.isRunning { candidates.append((timer.left(), .accentColor)) }
        if pomodoro.run.isRunning { candidates.append((pomodoro.run.left(), pomodoro.phase.color)) }
        return candidates.min { $0.0 < $1.0 }.map { (left: $0.0, color: $0.1) }
    }

    private func changed() {
        save()
        schedule()
    }

    /// One wake-up, for whichever run ends first.
    private func schedule() {
        wakeUp?.invalidate()
        wakeUp = nil
        let ends = [timer?.endsAt, pomodoro.run.endsAt].compactMap { $0 }
        guard let first = ends.min() else { return }
        let timer = Timer(fire: max(first, Date().addingTimeInterval(0.05)), interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { CountdownModel.shared.checkFinished() }
        }
        RunLoop.main.add(timer, forMode: .common)
        wakeUp = timer
    }

    private func checkFinished() {
        let now = Date()
        var finished: [String] = []
        if let endsAt = timer?.endsAt, endsAt <= now {
            let length = timer?.length ?? 0
            timer = nil
            finished.append("Your \(formatDuration(length, showSeconds: true)) timer is done.")
        }
        if let endsAt = pomodoro.run.endsAt, endsAt <= now {
            let done = pomodoro.phase
            advance(finished: true)
            finished.append(done == .focus
                ? "Focus round done. Time for a \(pomodoro.phase == .longBreak ? "long " : "")break."
                : "Break's over. Ready to focus?")
        }
        changed()
        guard !finished.isEmpty else { return }
        message = finished.joined(separator: " ")
        NSSound(named: "Glass")?.play()
        TaskbarLog.write("Countdown: \(message ?? "")")
        FlyoutController.shared.show(.timer)
    }

    private func save() {
        let saved = Saved(mode: mode, timer: timer, timerLength: timerLength, pomodoro: pomodoro, settings: settings)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }

    /// 04:59, or 1:04:59 over an hour.
    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%02d:%02d", minutes, secs)
    }
}

// MARK: - Views

struct CountdownFlyoutView: View {
    @ObservedObject var model: CountdownModel

    var body: some View {
        VStack(spacing: 0) {
            FlyoutHeader(title: "Timer", kind: .timer) {
                Picker("", selection: $model.mode) {
                    Text("Timer").tag(CountdownModel.Mode.timer)
                    Text("Pomodoro").tag(CountdownModel.Mode.pomodoro)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 150)
                .padding(.trailing, 4)
            }
            Divider().opacity(0.6)

            if let message = model.message {
                HStack(alignment: .top, spacing: 8) {
                    LucideIcon(.hourglass, size: 14)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("OK") { model.message = nil }
                        .controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.opacity(0.14)))
                .padding([.horizontal, .top], 10)
            }

            if model.mode == .timer {
                TimerPane(model: model)
            } else {
                PomodoroPane(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }
}

/// A ring that empties as time runs out, with the time left inside.
private struct CountdownRing: View {
    let run: CountdownModel.Run
    let color: Color
    let caption: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: run.isRunning ? 0.25 : 60)) { context in
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: max(0.0001, 1 - run.progress(at: context.date)))
                    .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: run.progress(at: context.date))
                VStack(spacing: 2) {
                    Text(CountdownModel.format(run.left(at: context.date)))
                        .font(.system(size: 30, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(run.isRunning ? Color.primary : Color.secondary)
                    Text(caption)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, height: 150)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(caption), \(formatDuration(run.left(at: context.date), showSeconds: true)) left")
        }
    }
}

private struct TimerPane: View {
    @ObservedObject var model: CountdownModel
    @State private var typed = ""
    private static let presets = [1, 3, 5, 10, 15, 20, 30, 45, 60]

    var body: some View {
        VStack(spacing: 12) {
            if let run = model.timer {
                CountdownRing(
                    run: run,
                    color: .accentColor,
                    caption: run.endsAt.map { "Ends \($0.formatted(date: .omitted, time: .shortened))" } ?? "Paused"
                )
                .padding(.top, 14)
                HStack(spacing: 14) {
                    RoundButton(icon: .x, help: "Cancel") { model.cancelTimer() }
                    RoundButton(icon: run.isRunning ? .pause : .play, help: run.isRunning ? "Pause" : "Carry on", filled: true) {
                        model.toggleTimer()
                    }
                    RoundButton(icon: .plus, help: "Add a minute") { model.addMinute() }
                }
            } else {
                Text(CountdownModel.format(model.timerLength))
                    .font(.system(size: 40, weight: .medium))
                    .monospacedDigit()
                    .padding(.top, 14)
                FlowLayout(spacing: 6) {
                    ForEach(Self.presets, id: \.self) { minutes in
                        Chip(title: minutes == 60 ? "1 h" : "\(minutes) min", selected: model.timerLength == TimeInterval(minutes * 60)) {
                            model.timerLength = TimeInterval(minutes * 60)
                        }
                    }
                }
                .padding(.horizontal, 14)
                HStack(spacing: 8) {
                    TextField("Or type a time, like 7:30 or 1h 15m", text: $typed)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
                        .onSubmit(start)
                        .onChange(of: typed) { _, text in
                            if let length = TimeCalculator.parseTimerLength(text) { model.timerLength = length }
                        }
                    AccentButton(title: "Start", icon: .play, action: start)
                }
                .padding(.horizontal, 14)
            }
            Spacer(minLength: 0)
        }
    }

    private func start() {
        if let length = TimeCalculator.parseTimerLength(typed) { model.timerLength = length }
        typed = ""
        model.startTimer()
    }
}

private struct PomodoroPane: View {
    @ObservedObject var model: CountdownModel

    var body: some View {
        let pomodoro = model.pomodoro
        VStack(spacing: 12) {
            CountdownRing(run: pomodoro.run, color: pomodoro.phase.color, caption: pomodoro.phase.title)
                .padding(.top, 14)

            // A dot for each focus round before the long break.
            HStack(spacing: 5) {
                ForEach(0..<model.settings.roundsBeforeLongBreak, id: \.self) { index in
                    Circle()
                        .fill(index < pomodoro.rounds ? pomodoro.phase.color : Color.primary.opacity(0.15))
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(pomodoro.rounds) of \(model.settings.roundsBeforeLongBreak) rounds done")

            HStack(spacing: 14) {
                RoundButton(icon: .rotateCcw, help: "Start over") { model.resetPomodoro() }
                RoundButton(icon: pomodoro.run.isRunning ? .pause : .play,
                            help: pomodoro.run.isRunning ? "Pause" : "Start", filled: true) { model.togglePomodoro() }
                RoundButton(icon: .skipForward, help: "Skip to the next part") { model.skipPhase() }
            }

            Divider().opacity(0.6).padding(.horizontal, 14)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    lengthPicker("Focus", \.focusMinutes, [15, 20, 25, 30, 45, 50, 60])
                    lengthPicker("Break", \.shortBreakMinutes, [3, 5, 10, 15])
                    lengthPicker("Long break", \.longBreakMinutes, [10, 15, 20, 30])
                }
            }
            .padding(.horizontal, 14)

            Toggle("Start the next part by itself", isOn: $model.settings.startsNextAutomatically)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
            Spacer(minLength: 0)
        }
    }

    private func lengthPicker(_ title: String, _ key: WritableKeyPath<CountdownModel.Settings, Int>, _ choices: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Picker(title, selection: Binding(get: { model.settings[keyPath: key] }, set: { model.settings[keyPath: key] = $0 })) {
                ForEach(choices, id: \.self) { Text("\($0) min").tag($0) }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 80)
        }
    }
}
