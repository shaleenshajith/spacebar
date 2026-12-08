import AppKit
import SwiftUI
import Carbon.HIToolbox

// MARK: - Popup window (Start menu, calendar, volume)

final class PopupPanel: NSPanel {
    var onDismiss: ((String) -> Void)?
    var keyHandler: ((NSEvent) -> Bool)?

    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true             // must come before `level`, it resets the level
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
    }

    // Takes keyboard focus without activating the app, so the app you were
    // using stays in front.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onDismiss?("lost keyboard focus")
    }

    override func cancelOperation(_ sender: Any?) {
        onDismiss?("cancel")
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let keyHandler, keyHandler(event) { return }
        super.sendEvent(event)
    }

    /// Spacebar has no menu bar, so no Edit menu gives text fields ⌘A, ⌘C, ⌘V, ⌘X
    /// and ⌘Z. Send those to the text being edited here instead.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if flags == .command || flags == [.command, .shift],
           let key = event.charactersIgnoringModifiers?.lowercased() {
            let shift = flags.contains(.shift)
            let action: Selector?
            switch key {
            case "a" where !shift: action = #selector(NSText.selectAll(_:))
            case "c" where !shift: action = #selector(NSText.copy(_:))
            case "v" where !shift: action = #selector(NSText.paste(_:))
            case "x" where !shift: action = #selector(NSText.cut(_:))
            case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
            default: action = nil
            }
            if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
enum Popup {
    static func show(_ panel: PopupPanel, at target: NSRect) {
        panel.setFrame(target.offsetBy(dx: 0, dy: -14), display: false)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }
    }

    static func hide(_ panel: PopupPanel) {
        panel.onDismiss = nil
        panel.keyHandler = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.1
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    /// Calls `close` when the user clicks anywhere outside Spacebar's own windows.
    static func outsideClickMonitor(_ close: @escaping () -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { _ in
            close()
        }
    }
}

struct PopupBackground: View {
    var body: some View {
        VisualEffectBackground(material: .popover, cornerRadius: 10)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
    }
}

// MARK: - Flyouts from the tray

/// Which flyouts are pinned. A pinned flyout stays open when you click
/// elsewhere, and closes only when you click its taskbar button again.
/// Kept between launches.
@MainActor
final class FlyoutPins: ObservableObject {
    static let shared = FlyoutPins()
    private static let key = "pinnedFlyouts"

    @Published private(set) var pinned: Set<String>

    private init() {
        pinned = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    func isPinned(_ kind: FlyoutController.Kind) -> Bool { pinned.contains(kind.rawValue) }

    func toggle(_ kind: FlyoutController.Kind) {
        if isPinned(kind) { pinned.remove(kind.rawValue) } else { pinned.insert(kind.rawValue) }
        UserDefaults.standard.set(Array(pinned).sorted(), forKey: Self.key)
    }
}

@MainActor
final class FlyoutController {
    enum Kind: String { case calendar, volume, calculator, stopwatch, todo }

    static let shared = FlyoutController()

    private struct OpenFlyout {
        let panel: PopupPanel
        var monitors: [Any] = []
    }

    private var flyouts: [Kind: OpenFlyout] = [:]
    private var outsideClickMonitor: Any?
    private var lastDismiss: [Kind: Date] = [:]

    /// Open flyouts that close when you click elsewhere.
    var unpinnedOpen: Set<Kind> {
        Set(flyouts.keys.filter { !FlyoutPins.shared.isPinned($0) })
    }

    /// Opens or closes a flyout. Flyouts open above the tray, at the right edge,
    /// to the left of any that are pinned open.
    func toggle(_ kind: Kind, on screen: NSScreen?) {
        if flyouts[kind] != nil {
            close(kind)
            return
        }
        // This press on the taskbar already closed it.
        if TaskbarPress.closedFlyouts.contains(kind) { return }
        // Ignore the click that just closed this flyout by leaving it.
        if let at = lastDismiss[kind], Date().timeIntervalSince(at) < 0.3 { return }
        closeUnpinned()
        guard let screen = screen ?? NSScreen.main else { return }
        open(kind, on: screen)
    }

    func close(_ kind: Kind) {
        guard let flyout = flyouts.removeValue(forKey: kind) else { return }
        lastDismiss[kind] = Date()
        flyout.monitors.forEach(NSEvent.removeMonitor)
        Popup.hide(flyout.panel)
        if flyouts.isEmpty, let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    /// Closes every flyout except pinned ones.
    func closeUnpinned() {
        unpinnedOpen.forEach(close)
    }

    /// Closes pinned flyouts too, for when the displays change.
    func closeAll() {
        Array(flyouts.keys).forEach(close)
    }

    private func open(_ kind: Kind, on screen: NSScreen) {
        StartMenuController.shared.close(reason: "flyout opened")
        PreviewController.shared.hide()
        DesktopLauncher.shared.close()

        let content: AnyView
        let size: NSSize
        var calendar: CalendarState?
        switch kind {
        case .calendar:
            let state = CalendarState()
            calendar = state
            content = AnyView(CalendarFlyoutView(state: state, close: { [weak self] in
                if !FlyoutPins.shared.isPinned(.calendar) { self?.close(.calendar) }
            }))
            size = NSSize(width: 300, height: 346)
        case .volume:
            content = AnyView(VolumeFlyoutView(volume: .shared))
            size = NSSize(width: 300, height: 78)
        case .calculator:
            content = AnyView(CalculatorView(model: .shared))
            size = NSSize(width: 300, height: 412)
        case .stopwatch:
            content = AnyView(StopwatchFlyoutView(model: .shared))
            size = NSSize(width: 300, height: 440)
        case .todo:
            content = AnyView(TodoFlyoutView(model: .shared))
            size = NSSize(width: 300, height: 440)
        }

        // Right edge, or just left of flyouts pinned open on this screen.
        let gap: CGFloat = 6
        var right = screen.frame.maxX - gap
        for other in flyouts.values where screen.frame.intersects(other.panel.frame) {
            right = min(right, other.panel.frame.minX - gap)
        }
        if right - size.width < screen.frame.minX + gap { right = screen.frame.maxX - gap }
        let target = NSRect(
            x: right - size.width,
            y: screen.frame.minY + TaskbarMetrics.height(for: screen) + gap,
            width: size.width,
            height: size.height
        )
        let panel = PopupPanel(frame: target)
        let host = FirstMouseHostingView(rootView: content)
        host.sizingOptions = []
        panel.contentView = host
        panel.onDismiss = { [weak self] _ in
            if !FlyoutPins.shared.isPinned(kind) { self?.close(kind) }
        }
        panel.keyHandler = { [weak self] event in
            if Int(event.keyCode) == kVK_Escape {
                // Esc first clears what's typed, then closes, unless pinned.
                let todo = TodoModel.shared
                if kind == .calculator, !CalculatorModel.shared.isClear {
                    CalculatorModel.shared.clear()
                } else if kind == .todo, todo.editingID != nil {
                    todo.editingID = nil
                } else if kind == .todo, !todo.draft.isEmpty {
                    todo.draft = ""
                } else if !FlyoutPins.shared.isPinned(kind) {
                    self?.close(kind)
                }
                return true
            }
            if kind == .calculator {
                return CalculatorModel.shared.handleKey(event)
            }
            switch Int(event.keyCode) {
            case kVK_UpArrow, kVK_PageUp, kVK_LeftArrow:
                guard let calendar else { return false }
                calendar.page(by: -1)
                return true
            case kVK_DownArrow, kVK_PageDown, kVK_RightArrow:
                guard let calendar else { return false }
                calendar.page(by: 1)
                return true
            default:
                return false
            }
        }

        var flyout = OpenFlyout(panel: panel)
        // Scrolling over the calendar pages through months.
        if let calendar, let monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak panel] event in
            guard event.window === panel else { return event }
            MainActor.assumeIsolated { calendar.scroll(event) }
            return nil
        }) {
            flyout.monitors.append(monitor)
        }
        flyouts[kind] = flyout
        Popup.show(panel, at: target)

        if outsideClickMonitor == nil {
            outsideClickMonitor = Popup.outsideClickMonitor { [weak self] in
                MainActor.assumeIsolated { self?.closeUnpinned() }
            }
        }
    }
}

/// The pin in a flyout's corner.
struct FlyoutPinButton: View {
    let kind: FlyoutController.Kind
    @ObservedObject var pins = FlyoutPins.shared
    @State private var hover = false

    var body: some View {
        let pinned = pins.isPinned(kind)
        Button { pins.toggle(kind) } label: {
            LucideIcon(.pin, size: 14, weight: 2.25, filled: pinned)
                .rotationEffect(.degrees(pinned ? 0 : 45))
                .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(hover ? 0.09 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(pinned ? "Unpin, so it closes when you click elsewhere"
                     : "Pin, so it stays open until you click its taskbar button again")
        .animation(.easeOut(duration: 0.15), value: pinned)
    }
}

// MARK: - Calendar

@MainActor
final class CalendarState: ObservableObject {
    /// The first day of the month on show.
    @Published private(set) var month: Date
    @Published var selected: Date?
    private var scrollAmount: CGFloat = 0
    let calendar = Calendar.current

    init() {
        month = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
    }

    var isShowingCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    func page(by months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) {
            month = next
        }
    }

    func goToToday() {
        month = calendar.dateInterval(of: .month, for: Date())?.start ?? month
        selected = nil
    }

    func scroll(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        if !event.hasPreciseScrollingDeltas {
            page(by: event.scrollingDeltaY > 0 ? -1 : 1)
            return
        }
        scrollAmount += event.scrollingDeltaY
        if abs(scrollAmount) > 30 {
            page(by: scrollAmount > 0 ? -1 : 1)
            scrollAmount = 0
        }
    }

    /// Six weeks, starting on the locale's first weekday.
    var days: [Date] {
        let weekday = calendar.component(.weekday, from: month)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: month) else { return [] }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var weekdaySymbols: [String] {
        let symbols = calendar.shortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (Array(symbols[first...]) + Array(symbols[..<first])).map { String($0.prefix(2)) }
    }
}

struct CalendarFlyoutView: View {
    @ObservedObject var state: CalendarState
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button(action: state.goToToday) {
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Go to today")
                Spacer(minLength: 8)
                FlyoutPinButton(kind: .calendar)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.top, 9)
            .padding(.bottom, 8)

            Divider().opacity(0.6)

            HStack(spacing: 2) {
                Text(state.month.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !state.isShowingCurrentMonth {
                    FlyoutIconButton(icon: .circleDot, help: "Today", action: state.goToToday)
                }
                FlyoutIconButton(icon: .chevronLeft, help: "Previous month") { state.page(by: -1) }
                FlyoutIconButton(icon: .chevronRight, help: "Next month") { state.page(by: 1) }
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)

            HStack(spacing: 0) {
                ForEach(Array(state.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(state.days, id: \.self) { day in
                    DayCell(day: day, state: state)
                }
            }
            .padding(.horizontal, 10)
            .id(state.month)
            .transition(.opacity)

            Spacer(minLength: 0)
            Divider().opacity(0.6)

            HStack {
                Spacer()
                Button("Open Calendar") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
                    close()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 16)
            .frame(height: 34)
        }
        .animation(.easeOut(duration: 0.15), value: state.month)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }
}

private struct DayCell: View {
    let day: Date
    @ObservedObject var state: CalendarState
    @State private var hover = false

    var body: some View {
        let calendar = state.calendar
        let isToday = calendar.isDateInToday(day)
        let inMonth = calendar.isDate(day, equalTo: state.month, toGranularity: .month)
        let isSelected = state.selected.map { calendar.isDate($0, inSameDayAs: day) } ?? false

        Text("\(calendar.component(.day, from: day))")
            .font(.system(size: 12, weight: isToday ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.55)))
            .frame(width: 32, height: 32)
            .background(
                Circle().fill(isToday ? Color.accentColor : Color.primary.opacity(hover ? 0.09 : 0))
            )
            .overlay(
                Circle().strokeBorder(Color.accentColor, lineWidth: isSelected && !isToday ? 1.5 : 0)
            )
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { state.selected = day }
            .help(day.formatted(date: .complete, time: .omitted))
    }
}

struct FlyoutIconButton: View {
    let icon: Lucide
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            LucideIcon(icon, size: 14, weight: 2.25)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(hover ? 0.09 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

// MARK: - Volume

struct VolumeFlyoutView: View {
    @ObservedObject var volume: VolumeModel
    @State private var hoverMute = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(volume.deviceName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 10) {
                Button(action: volume.toggleMute) {
                    LucideIcon(volume.icon, size: 18)
                        .frame(width: 30, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(hoverMute ? 0.09 : 0))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoverMute = $0 }
                .help(volume.isMuted ? "Unmute" : "Mute")

                Slider(
                    value: Binding(get: { Double(volume.level) }, set: { volume.setLevel(Float($0)) }),
                    in: 0...1
                )
                .controlSize(.small)
                .disabled(!volume.canSetLevel)

                Text("\(volume.percent)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .frame(width: 26, alignment: .trailing)
            }

            if !volume.canSetLevel {
                Text("This output's volume can't be changed from the Mac.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }
}
