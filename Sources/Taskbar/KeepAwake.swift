import AppKit
import IOKit.pwr_mgt
import SwiftUI

// MARK: - Keep awake

/// Holds a power assertion, as `caffeinate` does, so the Mac doesn't sleep
/// while it's on. Not kept between launches: quitting Spacebar lets it sleep.
@MainActor
final class KeepAwakeModel: ObservableObject {
    static let shared = KeepAwakeModel()
    private static let displayKey = "keepAwakeDisplay"

    /// When it turns itself off; distantFuture for "until I turn it off".
    @Published private(set) var until: Date?
    /// The length chosen, nil for "until I turn it off".
    @Published private(set) var minutes: Int?
    /// Keep the screen on too, not just the Mac.
    @Published var keepsDisplayOn: Bool {
        didSet {
            UserDefaults.standard.set(keepsDisplayOn, forKey: Self.displayKey)
            if isOn { assert() }
        }
    }

    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?

    static let choices: [(title: String, minutes: Int?)] = [
        ("15 min", 15), ("30 min", 30), ("1 h", 60), ("2 h", 120), ("4 h", 240), ("Until I Turn It Off", nil),
    ]

    private init() {
        keepsDisplayOn = UserDefaults.standard.object(forKey: Self.displayKey) as? Bool ?? true
    }

    var isOn: Bool { until != nil }
    var isIndefinite: Bool { until == .distantFuture }

    func turnOn(minutes: Int?) {
        until = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) } ?? .distantFuture
        self.minutes = minutes
        assert()
        timer?.invalidate()
        if let minutes {
            timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: false) { _ in
                MainActor.assumeIsolated { KeepAwakeModel.shared.turnOff() }
            }
        }
    }

    func turnOff() {
        until = nil
        minutes = nil
        timer?.invalidate()
        timer = nil
        release()
    }

    func toggle() {
        if isOn { turnOff() } else { turnOn(minutes: nil) }
    }

    private func assert() {
        release()
        let type = keepsDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Spacebar: Keep Awake" as CFString, &assertion)
        if result != kIOReturnSuccess {
            TaskbarLog.write("Keep Awake: couldn't hold the Mac awake (error \(result))")
        }
    }

    private func release() {
        if assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }

    var statusText: String {
        guard let until else { return "Your Mac sleeps as usual." }
        if until == .distantFuture { return "Awake until you turn it off." }
        return "Awake until \(until.formatted(date: .omitted, time: .shortened))."
    }
}

struct KeepAwakeFlyoutView: View {
    @ObservedObject var model: KeepAwakeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FlyoutHeader(title: "Keep Awake", kind: .keepAwake)
            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    LucideIcon(.coffee, size: 22)
                        .foregroundStyle(model.isOn ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.isOn ? "Staying awake" : "Off")
                            .font(.system(size: 14, weight: .semibold))
                        TimelineView(.everyMinute) { _ in
                            Text(model.statusText)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { model.isOn }, set: { _ in model.toggle() }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .accessibilityLabel("Keep awake")
                }

                Text("Stay awake for")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 6) {
                    ForEach(KeepAwakeModel.choices, id: \.title) { choice in
                        Chip(title: choice.title, selected: isChosen(choice.minutes)) {
                            model.turnOn(minutes: choice.minutes)
                        }
                    }
                }

                Toggle("Keep the screen on too", isOn: $model.keepsDisplayOn)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }

    private func isChosen(_ minutes: Int?) -> Bool {
        guard model.isOn else { return false }
        return minutes == nil ? model.isIndefinite : model.minutes == minutes
    }
}

/// Lays out its views in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

// MARK: - Light and dark

/// Switches macOS between light and dark mode, through System Events (macOS
/// asks once whether Spacebar may control it).
@MainActor
enum AppearanceSwitch {
    static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func toggle() {
        let script = """
            tell application "System Events" to tell appearance preferences to set dark mode to not dark mode
            """
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let errors = Pipe()
            process.standardError = errors
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return
            }
            let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            guard process.terminationStatus != 0 else { return }
            TaskbarLog.write("Dark mode switch failed: \(text.prefix(200))")
            if text.contains("-1743") || text.localizedCaseInsensitiveContains("not authorized") {
                DispatchQueue.main.async { askForAutomation() }
            }
        }
    }

    /// macOS said no: explain, and open the Automation list.
    private static func askForAutomation() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Allow Spacebar to switch dark mode?"
        alert.informativeText = "Spacebar switches dark mode through System Events. Turn on System Events under Spacebar in Privacy & Security › Automation, then try again."
        alert.addButton(withTitle: "Open Automation Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
