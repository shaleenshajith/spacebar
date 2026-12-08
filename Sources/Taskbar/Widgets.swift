import AppKit
import SwiftUI

/// The tray's widgets, in the order they sit left to right. The clock and the
/// Show Desktop strip are always there; the rest can be turned off in Settings.
enum TrayWidget: String, CaseIterable, Identifiable {
    case todo, timer, stopwatch, calculator, clipboard, screenTime, device, snake
    case media, keepAwake, appearance, volume

    var id: String { rawValue }

    var name: String {
        switch self {
        case .todo: return "To Do"
        case .timer: return "Timer & Pomodoro"
        case .stopwatch: return "Stopwatches"
        case .calculator: return "Calculator"
        case .clipboard: return "Clipboard History"
        case .screenTime: return "Screen Time"
        case .device: return "About This Mac"
        case .snake: return "Snake"
        case .media: return "Media Controls"
        case .keepAwake: return "Keep Awake"
        case .appearance: return "Dark Mode Switch"
        case .volume: return "Volume"
        }
    }

    var summary: String {
        switch self {
        case .todo: return "A quick task list, with a count of what's left."
        case .timer: return "Count down from any time, or work in Pomodoro rounds."
        case .stopwatch: return "Stopwatches that keep going while Spacebar is closed."
        case .calculator: return "A calculator you can type into."
        case .clipboard: return "What you've copied lately, to copy or paste again."
        case .screenTime: return "How long each app has been in front, day by day."
        case .device: return "Your Mac's model, chip, memory and more, ready to copy."
        case .snake: return "A quick game of snake."
        case .media: return "Play, pause and skip whatever is playing."
        case .keepAwake: return "Stop your Mac from sleeping for a while."
        case .appearance: return "Switch between light and dark mode in one click."
        case .volume: return "Volume and mute. Scroll over it to change the volume."
        }
    }

    var icon: Lucide {
        switch self {
        case .todo: return .circleCheck
        case .timer: return .hourglass
        case .stopwatch: return .timer
        case .calculator: return .calculator
        case .clipboard: return .clipboardList
        case .screenTime: return .chartNoAxesColumn
        case .device: return .laptop
        case .snake: return .gamepad2
        case .media: return .music
        case .keepAwake: return .coffee
        case .appearance: return .sunMoon
        case .volume: return .volume2
        }
    }
}

/// Which widgets are in the tray. Kept between launches.
@MainActor
final class TrayWidgets: ObservableObject {
    static let shared = TrayWidgets()
    private static let key = "hiddenTrayWidgets"

    /// Stored as the hidden ones, so widgets added in later versions show up.
    @Published private(set) var hidden: Set<String>

    private init() {
        hidden = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    var shown: [TrayWidget] { TrayWidget.allCases.filter { !hidden.contains($0.rawValue) } }

    func isShown(_ widget: TrayWidget) -> Bool { !hidden.contains(widget.rawValue) }

    func set(_ widget: TrayWidget, shown: Bool) {
        if shown { hidden.remove(widget.rawValue) } else { hidden.insert(widget.rawValue) }
        UserDefaults.standard.set(Array(hidden).sorted(), forKey: Self.key)
        if !shown, let kind = FlyoutController.Kind(rawValue: widget.rawValue) {
            FlyoutController.shared.close(kind)
        }
        if !shown, widget == .keepAwake { KeepAwakeModel.shared.turnOff() }
        startServices()
    }

    /// The widgets that keep watch in the background run only while shown.
    func startServices() {
        if isShown(.clipboard) { ClipboardModel.shared.start() } else { ClipboardModel.shared.stop() }
        if isShown(.screenTime) { ScreenTimeModel.shared.start() } else { ScreenTimeModel.shared.stop() }
    }

    func binding(_ widget: TrayWidget) -> Binding<Bool> {
        Binding(get: { self.isShown(widget) }, set: { self.set(widget, shown: $0) })
    }
}

// MARK: - Edit shortcuts

/// Spacebar has no menu bar, so no Edit menu gives text fields ⌘A, ⌘C, ⌘V, ⌘X
/// and ⌘Z. Its windows send those to the text being edited instead.
@MainActor
enum EditKeys {
    static func handle(_ event: NSEvent, from sender: Any?) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        guard flags == .command || flags == [.command, .shift],
              let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        let shift = flags.contains(.shift)
        let action: Selector?
        switch key {
        case "a" where !shift: action = #selector(NSText.selectAll(_:))
        case "c" where !shift: action = #selector(NSText.copy(_:))
        case "v" where !shift: action = #selector(NSText.paste(_:))
        case "x" where !shift: action = #selector(NSText.cut(_:))
        case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
        case "w" where !shift: action = #selector(NSWindow.performClose(_:))
        default: action = nil
        }
        guard let action else { return false }
        return NSApp.sendAction(action, to: nil, from: sender)
    }
}

/// A normal window (Settings, Welcome) that takes the edit shortcuts above.
final class SpacebarWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if EditKeys.handle(event, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - Small shared pieces

func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// "2 h 5 min", "45 min", "30 s".
func formatDuration(_ seconds: TimeInterval, showSeconds: Bool = false) -> String {
    let total = Int(max(0, seconds).rounded())
    let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
    if hours > 0 { return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h" }
    if minutes > 0 { return showSeconds && secs > 0 ? "\(minutes) min \(secs) s" : "\(minutes) min" }
    return showSeconds || secs > 0 ? "\(secs) s" : "0 min"
}

/// The header row every flyout starts with: a title, any buttons, then the pin.
struct FlyoutHeader<Buttons: View>: View {
    let title: String
    let kind: FlyoutController.Kind
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            buttons()
            FlyoutPinButton(kind: kind)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
    }
}

extension FlyoutHeader where Buttons == EmptyView {
    init(title: String, kind: FlyoutController.Kind) {
        self.init(title: title, kind: kind) { EmptyView() }
    }
}

/// A rounded button filled with the accent colour, for a flyout's main action.
struct AccentButton: View {
    let title: String
    var icon: Lucide? = nil
    var tint: Color = .accentColor
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { LucideIcon(icon, size: 12, filled: true) }
                Text(title)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Capsule().fill(tint.opacity(hover ? 0.85 : 1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// A small rounded choice, such as a preset time; filled when selected.
struct Chip: View {
    let title: String
    var selected = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(
                    Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(hover ? 0.13 : 0.07))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
