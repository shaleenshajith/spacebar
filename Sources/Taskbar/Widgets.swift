import AppKit
import SwiftUI

/// The tray's widgets, in the order they sit left to right to start with (drag
/// them in the tray to change it). The clock and the Show Desktop strip are
/// always there; the rest can be turned off in Settings.
enum TrayWidget: String, CaseIterable, Identifiable {
    case weather, todo, timer, stopwatch, calculator, clipboard, scanner, screenTime, device, system, snake
    case media, keepAwake, appearance, forceQuit, volume

    var id: String { rawValue }

    var name: String {
        switch self {
        case .weather: return "Weather"
        case .todo: return "To Do"
        case .timer: return "Timer & Pomodoro"
        case .stopwatch: return "Stopwatches"
        case .calculator: return "Calculator"
        case .clipboard: return "Clipboard History"
        case .scanner: return "Code Scanner"
        case .screenTime: return "Screen Time"
        case .device: return "About This Mac"
        case .system: return "System Monitor"
        case .snake: return "Snake"
        case .media: return "Media Controls"
        case .keepAwake: return "Keep Awake"
        case .appearance: return "Dark Mode Switch"
        case .forceQuit: return "Force Quit"
        case .volume: return "Volume"
        }
    }

    var summary: String {
        switch self {
        case .weather: return "The temperature now, and the forecast for the week. Uses Open-Meteo."
        case .todo: return "A quick task list, with a count of what's left."
        case .timer: return "Count down from any time, or work in Pomodoro rounds."
        case .stopwatch: return "Stopwatches that keep going while Spacebar is closed."
        case .calculator: return "A calculator you can type into."
        case .clipboard: return "What you've copied lately, to copy or paste again."
        case .scanner: return "Reads every QR code and barcode on the screen, in an area you pick, or in a copied picture: links, Wi-Fi, contacts and more."
        case .screenTime: return "How long you've been at the Mac this time, and each app's time by day, week and year."
        case .device: return "Your Mac's model, chip, memory and more, ready to copy."
        case .system: return "A ring for CPU, memory, disk and GPU, green to red. Rest the pointer on it for figures."
        case .snake: return "A quick game of snake."
        case .media: return "Play, pause and skip whatever is playing."
        case .keepAwake: return "Stop your Mac from sleeping for a while."
        case .appearance: return "Switch between light and dark mode in one click."
        case .forceQuit: return "The open apps, to force quit one, with any that aren't responding first."
        case .volume: return "Volume and mute. Scroll over it to change the volume."
        }
    }

    var icon: Lucide {
        switch self {
        case .weather: return .cloudSun
        case .todo: return .circleCheck
        case .timer: return .hourglass
        case .stopwatch: return .timer
        case .calculator: return .calculator
        case .clipboard: return .clipboardList
        case .scanner: return .scanQrCode
        case .screenTime: return .chartNoAxesColumn
        case .device: return .laptop
        case .system: return .circle
        case .snake: return .gamepad2
        case .media: return .music
        case .keepAwake: return .coffee
        case .appearance: return .sunMoon
        case .forceQuit: return .octagonX
        case .volume: return .volume2
        }
    }

    /// Its button's width in the tray, with the gap after it.
    var trayWidth: CGFloat {
        switch self {
        case .weather: return 56
        case .screenTime: return 60   // room for "9h 59m"; its button fits its text
        default: return 32
        }
    }
}

/// Which widgets are in the tray, and in what order. Kept between launches.
@MainActor
final class TrayWidgets: ObservableObject {
    static let shared = TrayWidgets()
    private static let key = "hiddenTrayWidgets"
    private static let orderKey = "trayWidgetOrder"

    /// The widgets that are on until you choose otherwise. The rest are a click
    /// away in Settings › Widgets.
    static let shownToStart: Set<TrayWidget> = [.todo, .volume]

    /// Stored as the hidden ones, so once you've chosen, widgets added in later
    /// versions show up.
    @Published private(set) var hidden: Set<String>
    /// Every widget, shown or not, left to right.
    @Published private(set) var order: [TrayWidget]
    /// The widget being dragged along the tray.
    @Published var dragging: TrayWidget?

    private init() {
        hidden = Self.hidden(saved: UserDefaults.standard.stringArray(forKey: Self.key))
        order = Self.order(saved: UserDefaults.standard.stringArray(forKey: Self.orderKey))
    }

    /// What's hidden: what you chose, or if you haven't, all but `shownToStart`.
    static func hidden(saved: [String]?) -> Set<String> {
        if let saved { return Set(saved) }
        return Set(TrayWidget.allCases.filter { !shownToStart.contains($0) }.map(\.rawValue))
    }

    var shown: [TrayWidget] { order.filter { !hidden.contains($0.rawValue) } }
    /// The widgets turned off, in tray order, for the arrow at the tray's start.
    var hiddenInOrder: [TrayWidget] { order.filter { hidden.contains($0.rawValue) } }

    /// The order you dragged them into. A widget from a later version goes
    /// after the one it follows in TrayWidget, or first.
    static func order(saved: [String]?) -> [TrayWidget] {
        var result: [TrayWidget] = []
        for widget in (saved ?? []).compactMap(TrayWidget.init(rawValue:)) where !result.contains(widget) {
            result.append(widget)
        }
        for (index, widget) in TrayWidget.allCases.enumerated() where !result.contains(widget) {
            let after = TrayWidget.allCases[..<index].reversed().first { result.contains($0) }
            let at = after.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(widget, at: at)
        }
        return result
    }

    /// `order` with `moving` just before `target`, or with nil, just after the
    /// last shown widget. Hidden widgets keep their places.
    static func reordered(_ order: [TrayWidget], moving: TrayWidget, before target: TrayWidget?,
                          shown: Set<TrayWidget>) -> [TrayWidget] {
        guard target != moving else { return order }
        var result = order.filter { $0 != moving }
        if let target, let index = result.firstIndex(of: target) {
            result.insert(moving, at: index)
        } else if let last = result.lastIndex(where: { shown.contains($0) }) {
            result.insert(moving, at: last + 1)
        } else {
            result.append(moving)
        }
        return result
    }

    /// Where a widget dragged to `pointerX` goes: before the first other widget
    /// whose middle is to the right of the pointer, or nil for the end.
    static func dropTarget(pointerX: CGFloat, others: [(widget: TrayWidget, midX: CGFloat)]) -> TrayWidget? {
        others.sorted { $0.midX < $1.midX }.first { $0.midX > pointerX }?.widget
    }

    func move(_ widget: TrayWidget, before target: TrayWidget?) {
        let next = Self.reordered(order, moving: widget, before: target, shown: Set(shown))
        guard next != order else { return }
        order = next
        UserDefaults.standard.set(next.map(\.rawValue), forKey: Self.orderKey)
    }

    /// One place left (-1) or right (1) among the shown widgets.
    func move(_ widget: TrayWidget, by offset: Int) {
        let shown = self.shown
        guard let index = shown.firstIndex(of: widget) else { return }
        if offset < 0, index > 0 {
            move(widget, before: shown[index - 1])
        } else if offset > 0, index + 1 < shown.count {
            move(widget, before: index + 2 < shown.count ? shown[index + 2] : nil)
        }
    }

    var hasCustomOrder: Bool { order != TrayWidget.allCases }

    func resetOrder() {
        order = TrayWidget.allCases
        UserDefaults.standard.removeObject(forKey: Self.orderKey)
    }

    /// A widget's right-click menu: moving or removing it, then the taskbar's own.
    func menu(for widget: TrayWidget, taskbar: NSMenu) -> NSMenu {
        let menu = NSMenu()
        let shown = self.shown
        let index = shown.firstIndex(of: widget) ?? 0
        menu.addAction("Move Left", symbol: "arrow.left") { self.move(widget, by: -1) }.isEnabled = index > 0
        menu.addAction("Move Right", symbol: "arrow.right") { self.move(widget, by: 1) }.isEnabled = index + 1 < shown.count
        menu.addAction("Remove \(widget.name) from the Tray", symbol: "minus.circle") { self.set(widget, shown: false) }
        menu.autoenablesItems = false
        menu.addItem(.separator())
        for item in taskbar.items {
            taskbar.removeItem(item)
            menu.addItem(item)
        }
        return menu
    }

    func isShown(_ widget: TrayWidget) -> Bool { !hidden.contains(widget.rawValue) }

    func set(_ widget: TrayWidget, shown: Bool) {
        if shown { hidden.remove(widget.rawValue) } else { hidden.insert(widget.rawValue) }
        UserDefaults.standard.set(Array(hidden).sorted(), forKey: Self.key)
        // Its list changed, so its size is wrong.
        FlyoutController.shared.close(.hiddenWidgets)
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
        if isShown(.system) { SystemMonitorModel.shared.start() } else { SystemMonitorModel.shared.stop() }
        if isShown(.weather) { WeatherModel.shared.start() } else { WeatherModel.shared.stop() }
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

// MARK: - Hidden widgets

/// The arrow at the start of the tray, as in Windows: the widgets you've
/// turned off, a hover away. Shown only when some are off.
struct HiddenWidgetsButton: View {
    let menu: () -> NSMenu

    var body: some View {
        TrayFlyoutButton(kind: .hiddenWidgets, tooltip: "Hidden widgets", menu: menu, width: 20) {
            LucideIcon(.chevronUp, size: 15, weight: 2.25)
        }
    }
}

/// The widgets that aren't in the tray, as tiles. Choosing one opens its
/// flyout; right-click one to put it back in the tray.
struct HiddenWidgetsFlyoutView: View {
    let widgets: [TrayWidget]

    static let columns = 4
    static let tile = CGSize(width: 72, height: 60)
    private static let footer: CGFloat = 32

    static func size(count: Int) -> NSSize {
        let columns = min(max(count, 1), Self.columns)
        let rows = max(1, (count + Self.columns - 1) / Self.columns)
        return NSSize(width: max(CGFloat(columns) * tile.width + 12, 170),
                      height: CGFloat(rows) * tile.height + 12 + footer)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(stride(from: 0, to: widgets.count, by: Self.columns)), id: \.self) { start in
                    HStack(spacing: 0) {
                        ForEach(widgets[start..<min(start + Self.columns, widgets.count)]) { widget in
                            HiddenWidgetTile(widget: widget)
                        }
                    }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            Divider().opacity(0.6)
            Button("Choose Widgets…") {
                FlyoutController.shared.close(.hiddenWidgets)
                SpacebarWindows.shared.showSettings(.widgets)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity)
            .frame(height: Self.footer - 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }
}

private struct HiddenWidgetTile: View {
    let widget: TrayWidget
    @State private var hover = false

    var body: some View {
        Button { FlyoutController.shared.openHidden(widget) } label: {
            VStack(spacing: 4) {
                LucideIcon(widget.icon, size: 18)
                Text(widget.name)
                    .font(.system(size: 10.5))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 2)
            .frame(width: HiddenWidgetsFlyoutView.tile.width, height: HiddenWidgetsFlyoutView.tile.height)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.09 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(widget.summary)
        .contextMenu {
            Button("Add \(widget.name) to the Tray") { TrayWidgets.shared.set(widget, shown: true) }
        }
        .accessibilityLabel(widget.name)
    }
}
