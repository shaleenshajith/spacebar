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

    /// The edit shortcuts (see EditKeys), and ⌘W to close.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            cancelOperation(nil)
            return true
        }
        if EditKeys.handle(event, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
enum Popup {
    /// `takesFocus: false` shows it without taking the keyboard, as when
    /// resting the pointer on a button opens it.
    static func show(_ panel: PopupPanel, at target: NSRect, takesFocus: Bool = true) {
        panel.setFrame(target.offsetBy(dx: 0, dy: -14), display: false)
        panel.alphaValue = 0
        if takesFocus { panel.makeKeyAndOrderFront(nil) } else { panel.orderFront(nil) }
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

/// Which flyouts are pinned: clicked open, or pinned with the pin in their
/// corner. A pinned flyout stays open when you click elsewhere, until its
/// button is clicked again or Esc. Only while it's open (see FlyoutController.close).
@MainActor
final class FlyoutPins: ObservableObject {
    static let shared = FlyoutPins()

    @Published private(set) var pinned: Set<String> = []

    private init() {
        // Before 1.4 the calendar's pin was kept between launches.
        UserDefaults.standard.removeObject(forKey: "pinnedFlyouts")
    }

    func isPinned(_ kind: FlyoutController.Kind) -> Bool { pinned.contains(kind.rawValue) }

    func toggle(_ kind: FlyoutController.Kind) {
        if isPinned(kind) { pinned.remove(kind.rawValue) } else { pinned.insert(kind.rawValue) }
    }
}

@MainActor
final class FlyoutController {
    /// Named as the tray widgets are (see TrayWidget), plus the calendar, the
    /// Home button's favourites and the hidden widgets.
    enum Kind: String, CaseIterable {
        case calendar, volume, calculator, stopwatch, todo, clipboard, timer, keepAwake, media, snake, screenTime, device
        case system, weather, forceQuit, scanner, home, hiddenWidgets
    }

    /// Every flyout opens when the pointer rests on its button and closes when
    /// it leaves. A click on the button pins it open; another click, or Esc,
    /// closes it. Except Home, whose click opens the home folder.
    static let hoverKinds = Set(Kind.allCases)

    static let shared = FlyoutController()

    private struct OpenFlyout {
        let panel: PopupPanel
        var monitors: [Any] = []
    }

    private var flyouts: [Kind: OpenFlyout] = [:]
    private var outsideClickMonitor: Any?
    private var lastDismiss: [Kind: Date] = [:]

    /// The hover button under the pointer. A press on it leaves its own flyout
    /// open (see TaskbarPanel.sendEvent), so the click can pin it.
    private(set) var hoveredButton: Kind?
    private var hoverButtonFrames: [Kind: NSRect] = [:]
    private var hoverScreen: NSScreen?
    private var hoverDelay: Timer?
    /// Opened by hovering, and so closing when the pointer leaves.
    private var peeking: Set<Kind> = []
    private var pointerLeft: [Kind: Date] = [:]
    private var peekWatch: Timer?

    /// Open flyouts that close when you click elsewhere.
    var unpinnedOpen: Set<Kind> {
        Set(flyouts.keys.filter { !FlyoutPins.shared.isPinned($0) })
    }

    /// One opened some other way than by hovering, and not pinned: a Start menu
    /// that's only peeking shouldn't close it.
    var hasUnpinnedOpenedOnPurpose: Bool { !unpinnedOpen.subtracting(peeking).isEmpty }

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
        if kind == .media { MediaModel.shared.stopWatching() }
        if kind == .system { SystemMonitorModel.shared.setOpen(false) }
        if kind == .weather { WeatherModel.shared.isChoosingPlace = false }
        if kind == .calendar { WorldClockModel.shared.isAdding = false }
        if Self.hoverKinds.contains(kind) {
            // Pinned only while open, so the next hover peeks again.
            if FlyoutPins.shared.isPinned(kind) { FlyoutPins.shared.toggle(kind) }
            peeking.remove(kind)
            pointerLeft[kind] = nil
        }
        if kind == .snake { SnakeModel.shared.pause() }
        flyout.monitors.forEach(NSEvent.removeMonitor)
        Popup.hide(flyout.panel)
        if flyouts.isEmpty, let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    /// Closes every flyout except pinned ones (and any in `kept`).
    func closeUnpinned(except kept: Set<Kind> = []) {
        unpinnedOpen.subtracting(kept).forEach(close)
    }

    // MARK: Hover

    /// The pointer came onto or left a hover button: after a moment, peek.
    /// Sooner if another widget is already peeking, so moving along the tray
    /// goes from one to the next.
    func hoverButton(_ kind: Kind, inside: Bool, view: NSView) {
        hoverDelay?.invalidate()
        hoverDelay = nil
        guard inside else {
            if hoveredButton == kind { hoveredButton = nil }
            return
        }
        hoveredButton = kind
        if let window = view.window {
            hoverButtonFrames[kind] = window.convertToScreen(view.convert(view.bounds, to: nil))
        }
        guard flyouts[kind] == nil else { return }
        hoverScreen = view.window?.screen
        let delay = peeking.isEmpty ? 0.3 : 0.15
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated { FlyoutController.shared.peek(kind) }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverDelay = timer
    }

    /// A click on a hover button pins its flyout open, opening it if it isn't;
    /// a click when it's pinned closes it.
    func clickHoverButton(_ kind: Kind, on screen: NSScreen?) {
        hoverDelay?.invalidate()
        hoverDelay = nil
        let pins = FlyoutPins.shared
        if flyouts[kind] != nil {
            if pins.isPinned(kind) {
                close(kind)
            } else {
                pins.toggle(kind)
                peeking.remove(kind)
                // Ready for typing, as in the calculator or To Do.
                flyouts[kind]?.panel.makeKey()
            }
            return
        }
        if TaskbarPress.closedFlyouts.contains(kind) { return }
        guard let screen = screen ?? NSScreen.main else { return }
        closeUnpinned()
        open(kind, on: screen)
        if !pins.isPinned(kind) { pins.toggle(kind) }
    }

    private func peek(_ kind: Kind) {
        hoverDelay = nil
        let start = StartMenuController.shared
        guard hoveredButton == kind, flyouts[kind] == nil, NSEvent.pressedMouseButtons == 0,
              !start.isOpen || start.isPeeking, !DesktopLauncher.shared.isOpen,
              let screen = hoverScreen ?? NSScreen.main else { return }
        // One peek at a time: this one takes over from the last.
        peeking.filter { $0 != kind }.forEach(close)
        open(kind, on: screen, takesFocus: false)
        peeking.insert(kind)
        pointerLeft[kind] = nil
        guard peekWatch == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { FlyoutController.shared.watchPeeks() }
        }
        RunLoop.main.add(timer, forMode: .common)
        peekWatch = timer
    }

    /// Closes a peeking flyout once the pointer has been off both it and its
    /// button for a moment, long enough to cross the gap between them.
    private func watchPeeks() {
        let pointer = NSEvent.mouseLocation
        // A menu open from the flyout, or a drag, keeps it.
        let busy = NSEvent.pressedMouseButtons != 0 || RunLoop.current.currentMode == .eventTracking
        for kind in peeking {
            guard let panel = flyouts[kind]?.panel, !FlyoutPins.shared.isPinned(kind), !panel.isKeyWindow else {
                // Closed, pinned, or clicked into, so it now closes as other flyouts do.
                peeking.remove(kind)
                pointerLeft[kind] = nil
                continue
            }
            let over = panel.frame.insetBy(dx: -4, dy: -4).contains(pointer)
                || (hoverButtonFrames[kind]?.insetBy(dx: -2, dy: -2).contains(pointer) ?? false)
            if over || busy {
                pointerLeft[kind] = nil
                continue
            }
            let left = pointerLeft[kind] ?? Date()
            pointerLeft[kind] = left
            if Date().timeIntervalSince(left) > 0.35 { close(kind) }
        }
        if peeking.isEmpty {
            peekWatch?.invalidate()
            peekWatch = nil
        }
    }

    /// Where something at the bottom right of a screen should end: the screen's
    /// edge, or just left of the flyouts open there, if it still fits.
    func freeRightEdge(on screen: NSScreen, gap: CGFloat, width: CGFloat) -> CGFloat {
        var right = screen.frame.maxX - gap
        for other in flyouts.values where screen.frame.intersects(other.panel.frame) && other.panel.isVisible {
            right = min(right, other.panel.frame.minX - gap)
        }
        return right - width < screen.frame.minX + gap ? screen.frame.maxX - gap : right
    }

    /// A widget chosen from the hidden widgets: its flyout opens, ready for
    /// typing. Not pinned, as it has no button in the tray to close it with:
    /// clicking elsewhere or Esc does.
    func openHidden(_ widget: TrayWidget) {
        let screen = flyouts[.hiddenWidgets]?.panel.screen ?? NSScreen.main
        close(.hiddenWidgets)
        guard let kind = Kind(rawValue: widget.rawValue) else {
            // The Dark Mode Switch has no flyout: choosing it switches.
            if widget == .appearance { AppearanceSwitch.toggle() }
            return
        }
        if let open = flyouts[kind] {
            open.panel.makeKey()
            return
        }
        guard let screen else { return }
        closeUnpinned()
        open(kind, on: screen)
    }

    /// Closes pinned flyouts too, for when the displays change.
    func closeAll() {
        Array(flyouts.keys).forEach(close)
    }

    var openKinds: Set<Kind> { Set(flyouts.keys) }

    /// Opens a flyout if it isn't open, say when a timer finishes.
    func show(_ kind: Kind) {
        guard flyouts[kind] == nil, let screen = NSScreen.underMouse ?? NSScreen.main else { return }
        open(kind, on: screen)
    }

    /// Grows or shrinks an open flyout, keeping its bottom edge where it is.
    func setHeight(_ height: CGFloat, for kind: Kind) {
        guard let panel = flyouts[kind]?.panel, abs(panel.frame.height - height) > 0.5 else { return }
        var frame = panel.frame
        frame.size.height = height
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().setFrame(frame, display: true)
        }
    }

    /// The calendar's height: the calendar itself, then the world clock.
    static func calendarHeight() -> CGFloat { 350 + WorldClockModel.shared.height }

    private func open(_ kind: Kind, on screen: NSScreen, takesFocus: Bool = true) {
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
            size = NSSize(width: 300, height: Self.calendarHeight())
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
        case .clipboard:
            ClipboardModel.shared.search = ""
            content = AnyView(ClipboardFlyoutView(model: .shared))
            size = NSSize(width: 320, height: 460)
        case .timer:
            content = AnyView(CountdownFlyoutView(model: .shared))
            size = NSSize(width: 300, height: 400)
        case .keepAwake:
            content = AnyView(KeepAwakeFlyoutView(model: .shared))
            size = NSSize(width: 300, height: 232)
        case .media:
            content = AnyView(MediaFlyoutView(model: .shared))
            size = NSSize(width: 300, height: 196)
        case .snake:
            content = AnyView(SnakeFlyoutView(model: .shared))
            size = NSSize(width: 300, height: 290)
        case .screenTime:
            content = AnyView(ScreenTimeFlyoutView(model: .shared))
            size = NSSize(width: ScreenTimeFlyoutView.width, height: ScreenTimeFlyoutView.height)
        case .device:
            content = AnyView(DeviceFlyoutView(model: .shared))
            size = NSSize(width: 340, height: 440)
        case .system:
            SystemMonitorModel.shared.setOpen(true)
            content = AnyView(SystemMonitorFlyoutView(model: .shared))
            size = NSSize(width: SystemMonitorFlyoutView.width,
                          height: SystemMonitorFlyoutView.height(notes: SystemMonitorModel.shared.notes.count))
        case .forceQuit:
            content = AnyView(ForceQuitFlyoutView())
            size = NSSize(width: ForceQuitFlyoutView.width, height: ForceQuitFlyoutView.height(apps: ForceQuitFlyoutView.apps().count))
        case .scanner:
            let scanner = CodeScanner.shared
            content = AnyView(ScannerFlyoutView(model: scanner))
            size = NSSize(width: ScannerFlyoutView.width,
                          height: ScannerFlyoutView.height(state: scanner.state, codes: scanner.codes.count))
        case .weather:
            WeatherModel.shared.refreshIfStale()
            content = AnyView(WeatherFlyoutView(model: .shared))
            size = NSSize(width: WeatherFlyoutView.width, height: WeatherFlyoutView.height)
        case .home:
            let favourites = FinderFavourite.all()
            content = AnyView(HomeFlyoutView(favourites: favourites, close: { [weak self] in self?.close(.home) }))
            size = NSSize(width: HomeFlyoutView.width, height: HomeFlyoutView.height(favourites: favourites.count))
        case .hiddenWidgets:
            let hidden = TrayWidgets.shared.hiddenInOrder
            content = AnyView(HiddenWidgetsFlyoutView(widgets: hidden))
            size = HiddenWidgetsFlyoutView.size(count: hidden.count)
        }

        // Right edge, or just left of flyouts pinned open on this screen.
        let gap: CGFloat = 6
        let right = freeRightEdge(on: screen, gap: gap, width: size.width)
        var target = NSRect(
            x: right - size.width,
            y: screen.frame.minY + TaskbarMetrics.height(for: screen) + gap,
            width: size.width,
            height: size.height
        )
        if kind == .home || kind == .hiddenWidgets, let button = hoverButtonFrames[kind] {
            // Above its button, not at the tray's end: Home's icons in line with
            // its own, the hidden widgets centred over the arrow.
            let left = kind == .home ? button.minX - 5 : button.midX - size.width / 2
            target.origin.x = min(max(left, screen.frame.minX + gap), screen.frame.maxX - gap - size.width)
        }
        let panel = PopupPanel(frame: target)
        let host = FirstMouseHostingView(rootView: content)
        host.sizingOptions = []
        panel.contentView = host
        panel.onDismiss = { [weak self] _ in
            if kind == .snake { SnakeModel.shared.pause() }
            if !FlyoutPins.shared.isPinned(kind) { self?.close(kind) }
        }
        panel.keyHandler = { [weak self] event in
            if Int(event.keyCode) == kVK_Escape {
                // Esc first clears what's typed, then closes, unless pinned.
                let todo = TodoModel.shared
                let worldClock = WorldClockModel.shared
                if kind == .calculator, !CalculatorModel.shared.isClear {
                    CalculatorModel.shared.clear()
                } else if kind == .todo, todo.editingID != nil {
                    todo.editingID = nil
                } else if kind == .todo, !todo.draft.isEmpty {
                    todo.draft = ""
                } else if kind == .clipboard, !ClipboardModel.shared.search.isEmpty {
                    ClipboardModel.shared.search = ""
                } else if kind == .calendar, worldClock.isAdding, !worldClock.search.isEmpty {
                    worldClock.search = ""
                } else if kind == .calendar, worldClock.isAdding {
                    worldClock.isAdding = false
                } else if kind == .calendar, let calendar, calendar.showsTimeCalculator, !calendar.timeCalculator.input.isEmpty {
                    calendar.timeCalculator.input = ""
                } else if kind == .snake, SnakeModel.shared.state == .playing {
                    SnakeModel.shared.pause()
                } else if !FlyoutPins.shared.isPinned(kind) || Self.hoverKinds.contains(kind) {
                    // A widget pinned with a click closes with Esc too.
                    self?.close(kind)
                }
                return true
            }
            switch kind {
            case .calculator:
                return CalculatorModel.shared.handleKey(event)
            case .snake:
                return SnakeModel.shared.handleKey(event)
            case .clipboard:
                return Self.clipboardKey(event)
            case .calendar:
                // Arrows page months, or move through the cities you could add.
                if WorldClockModel.shared.isAdding { return Self.worldClockKey(event) }
                guard let calendar, !calendar.showsTimeCalculator else { return false }
                switch Int(event.keyCode) {
                case kVK_UpArrow, kVK_PageUp, kVK_LeftArrow:
                    calendar.page(by: -1)
                    return true
                case kVK_DownArrow, kVK_PageDown, kVK_RightArrow:
                    calendar.page(by: 1)
                    return true
                default:
                    return false
                }
            default:
                return false
            }
        }

        var flyout = OpenFlyout(panel: panel)
        // Scrolling over the calendar pages through months.
        if let calendar, let monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak panel] event in
            guard event.window === panel else { return event }
            let handled = MainActor.assumeIsolated {
                // Over the calendar, scrolling pages through months.
                // (Window coordinates count up from the bottom.)
                guard !calendar.showsTimeCalculator, !WorldClockModel.shared.isAdding, let panel,
                      event.locationInWindow.y > panel.frame.height - 320 else { return false }
                calendar.scroll(event)
                return true
            }
            return handled ? nil : event
        }) {
            flyout.monitors.append(monitor)
        }
        flyouts[kind] = flyout
        Popup.show(panel, at: target, takesFocus: takesFocus)

        if outsideClickMonitor == nil {
            outsideClickMonitor = Popup.outsideClickMonitor { [weak self] in
                MainActor.assumeIsolated { self?.closeUnpinned() }
            }
        }
    }
}

extension FlyoutController {
    /// Adding a world clock: the arrows move through the matches, Return adds one.
    fileprivate static func worldClockKey(_ event: NSEvent) -> Bool {
        let model = WorldClockModel.shared
        guard event.modifierFlags.intersection([.command, .shift, .control, .option]).isEmpty else { return false }
        switch Int(event.keyCode) {
        case kVK_UpArrow:
            model.moveSelection(by: -1)
        case kVK_DownArrow:
            model.moveSelection(by: 1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            model.addSelected()
        default:
            return false
        }
        return true
    }

    /// Return pastes the first match; ⌘1 to ⌘9 paste that one.
    fileprivate static func clipboardKey(_ event: NSEvent) -> Bool {
        let model = ClipboardModel.shared
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if flags.isEmpty, Int(event.keyCode) == kVK_Return || Int(event.keyCode) == kVK_ANSI_KeypadEnter {
            guard let first = model.filtered.first else { return true }
            model.choose(first, paste: model.pastesAfterChoosing)
            return true
        }
        if flags == .command, let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(digit) {
            let entries = model.filtered
            guard entries.indices.contains(digit - 1) else { return true }
            model.choose(entries[digit - 1], paste: model.pastesAfterChoosing)
            return true
        }
        return false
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
        .accessibilityLabel(pinned ? "Unpin" : "Pin")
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
    /// The time calculator in place of the month.
    @Published var showsTimeCalculator = false
    let timeCalculator = TimeCalculatorState()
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
    @ObservedObject var worldClock = WorldClockModel.shared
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
                FlyoutIconButton(
                    icon: .clock,
                    help: state.showsTimeCalculator && !worldClock.isAdding ? "Back to the calendar" : "Time calculator",
                    isOn: state.showsTimeCalculator && !worldClock.isAdding
                ) {
                    if worldClock.isAdding {
                        worldClock.isAdding = false
                        state.showsTimeCalculator = true
                    } else {
                        state.showsTimeCalculator.toggle()
                    }
                }
                FlyoutPinButton(kind: .calendar)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.top, 9)
            .padding(.bottom, 8)

            Divider().opacity(0.6)

            Group {
                if worldClock.isAdding {
                    WorldClockSearchView(model: worldClock)
                } else if state.showsTimeCalculator {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Time Calculator")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                        TimeCalculatorView(state: state.timeCalculator)
                            .padding(.horizontal, 2)
                    }
                } else {
                    month
                }
            }
            .frame(height: 272, alignment: .top)

            Divider().opacity(0.6)
            WorldClockView(model: worldClock)
                .padding(.bottom, 4)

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
        .onChange(of: worldClock.height) { _, _ in
            FlyoutController.shared.setHeight(FlyoutController.calendarHeight(), for: .calendar)
        }
    }

    private var month: some View {
        VStack(alignment: .leading, spacing: 0) {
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
        }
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
    /// Shows it switched on, in the accent colour.
    var isOn = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            LucideIcon(icon, size: 14, weight: 2.25)
                .modifier(AccentWhenOn(isOn: isOn))
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isOn ? Color.accentColor.opacity(0.15) : Color.primary.opacity(hover ? 0.09 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The accent colour when on; otherwise whatever colour the button was given.
private struct AccentWhenOn: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.foregroundStyle(Color.accentColor) } else { content }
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
                .accessibilityLabel(volume.isMuted ? "Unmute" : "Mute")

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
