import AppKit
import SwiftUI

@MainActor
enum TaskbarMetrics {
    static let defaultHeight: CGFloat = 36
    static let buttonHeight: CGFloat = 28
    static let iconSize: CGFloat = 20

    /// The clock, Show Desktop and some room, plus each widget's button, and
    /// the arrow to the hidden widgets if there are any.
    static func trayWidth(widgets: [TrayWidget], anyHidden: Bool = false) -> CGFloat {
        widgets.reduce(anyHidden ? 184 : 162) { $0 + $1.trayWidth }
    }

    /// Matches the strip macOS keeps free for the Dock, when that's in use
    /// (see DockReserve), so windows stop exactly at the taskbar's edge.
    static func height(for screen: NSScreen) -> CGFloat {
        let reserved = screen.visibleFrame.minY - screen.frame.minY
        if DockReserve.isEnabled, (30...64).contains(reserved) { return reserved }
        return defaultHeight
    }
}

extension NSColor {
    /// Opaque, so the Dock tucked underneath never shows through.
    static let taskbarBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.125, green: 0.125, blue: 0.135, alpha: 1)
            : NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1)
    }
}

// MARK: - Window

final class TaskbarPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true             // must come before `level`, it resets the level
        level = .statusBar                 // above normal windows and the Dock
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
    }

    // Clicking the taskbar must never take focus away from the app you're using.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Any click on the taskbar closes the Start menu and flyouts that aren't pinned. The press
    /// remembers what it closed, so the button that opened a popup closes it
    /// rather than opening it again when the button is released.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            PreviewController.shared.hide()
            let flyouts = FlyoutController.shared
            let start = StartMenuController.shared
            // A click on a hover button pins its flyout, so the press leaves that one open.
            let kept: Set<FlyoutController.Kind> = event.type == .leftMouseDown
                ? Set([flyouts.hoveredButton].compactMap { $0 }) : []
            // Likewise a click on the Start button keeps the menu it opened by hovering.
            let keepStart = event.type == .leftMouseDown && start.isPeeking && start.isButtonHovered
            TaskbarPress.closedStartMenu = start.isOpen && !keepStart
            TaskbarPress.closedFlyouts = flyouts.unpinnedOpen.subtracting(kept)
            TaskbarPress.closedLauncher = DesktopLauncher.shared.isOpen
            DesktopLauncher.shared.close()
            if !keepStart { start.close(reason: "taskbar clicked") }
            flyouts.closeUnpinned(except: kept)
            if event.type == .leftMouseDown { TrayDrag.shared.press(event, in: self) }
            super.sendEvent(event)
        case .leftMouseDragged:
            // Dragging a widget moves it, and goes no further.
            if TrayDrag.shared.drag(event, in: self) { return }
            super.sendEvent(event)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            super.sendEvent(event)
            if event.type == .leftMouseUp { TrayDrag.shared.release() }
            TaskbarPress.reset()
        default:
            super.sendEvent(event)
        }
    }
}

/// What the current press on the taskbar closed (see TaskbarPanel.sendEvent).
@MainActor
enum TaskbarPress {
    static var closedStartMenu = false
    static var closedFlyouts: Set<FlyoutController.Kind> = []
    static var closedLauncher = false

    static func reset() {
        closedStartMenu = false
        closedFlyouts = []
        closedLauncher = false
    }
}

/// One taskbar per display, rebuilt when displays change.
@MainActor
final class TaskbarController {
    private var panels: [TaskbarPanel] = []

    func rebuild() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()

        for screen in NSScreen.screens {
            let frame = NSRect(
                x: screen.frame.minX,
                y: screen.frame.minY,
                width: screen.frame.width,
                height: TaskbarMetrics.height(for: screen)
            )
            let panel = TaskbarPanel(frame: frame)
            let view = TaskbarView(model: .shared, displayUUID: screen.displayUUID) { [weak panel] _ in
                StartMenuController.shared.toggle(on: panel?.screen ?? screen, source: "Start button")
            }
            let host = FirstMouseHostingView(rootView: view)
            host.sizingOptions = []
            panel.contentView = host
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }
}

// MARK: - Bar

struct TaskbarView: View {
    @ObservedObject var model: TaskbarModel
    @ObservedObject var widgets = TrayWidgets.shared
    /// This display's UUID, so each display shows its own desktops.
    let displayUUID: String?
    let openStart: (NSView) -> Void

    private var groups: [DesktopGroup] {
        model.groups.filter { group in
            guard let owner = group.space?.displayUUID, let displayUUID else { return true }
            return owner == displayUUID
        }
    }

    var body: some View {
        let trayWidth = TaskbarMetrics.trayWidth(widgets: widgets.shown, anyHidden: !widgets.hiddenInOrder.isEmpty)
        ZStack(alignment: .top) {
            Color(nsColor: .taskbarBackground)
            MouseCatcher(menu: { model.taskbarMenu() })

            HStack(spacing: 0) {
                if model.centered {
                    Color.clear.frame(width: trayWidth)
                    Spacer(minLength: 0)
                    apps.layoutPriority(1)
                    Spacer(minLength: 0)
                } else {
                    apps.layoutPriority(1)
                    Spacer(minLength: 0)
                }
                TrayView(model: model, widgets: widgets)
                    .frame(width: trayWidth)
            }
            .frame(maxHeight: .infinity)

            Rectangle()
                .fill(Color.primary.opacity(0.14))
                .frame(height: 0.5)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var apps: some View {
        HStack(spacing: 4) {
            StartButton(open: openStart, menu: { model.startButtonMenu() })
            HomeButton()
            TrashButton()
            if !model.launchers.isEmpty {
                HStack(spacing: 1) {
                    ForEach(model.launchers) { item in
                        TaskButton(item: item, showLabel: false, model: model)
                    }
                }
            }
            ForEach(groups) { group in
                DesktopGroupView(group: group, showLabels: model.showLabels, model: model)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 4)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.layoutVersion)
        .animation(.easeOut(duration: 0.2), value: model.showLabels)
    }
}

// MARK: - Desktop groups

struct DesktopGroupView: View {
    let group: DesktopGroup
    let showLabels: Bool
    let model: TaskbarModel

    static let cornerRadius: CGFloat = 6

    var body: some View {
        if let space = group.space {
            // One rounded box per desktop: the number, then its apps edge to edge.
            HStack(spacing: 0) {
                DesktopBadge(
                    space: space,
                    title: group.title,
                    isEmpty: group.items.isEmpty,
                    onClick: { view in
                        if group.items.isEmpty {
                            DesktopLauncher.shared.toggle(for: space, from: view)
                        } else {
                            model.switchToDesktop(group)
                        }
                    },
                    menu: { model.taskbarMenu() }
                )
                // A full-height line between the number and the apps.
                if !group.items.isEmpty {
                    Rectangle()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: 1)
                        .allowsHitTesting(false)
                }
                ForEach(group.items) { item in
                    TaskButton(item: item, showLabel: showLabels, model: model, style: .flat)
                        .transition(.opacity)
                }
            }
            .frame(height: TaskbarMetrics.buttonHeight)
            .background(Color.primary.opacity(space.isCurrent ? 0.07 : 0.04))
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        } else {
            HStack(spacing: 1) {
                ForEach(group.items) { item in
                    TaskButton(item: item, showLabel: showLabels, model: model)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
        }
    }
}

struct DesktopBadge: View {
    let space: SpaceInfo
    let title: String
    let isEmpty: Bool
    let onClick: (NSView) -> Void
    let menu: () -> NSMenu
    @State private var hover = false

    var body: some View {
        // Just the number, brighter for the desktop you're on.
        label
            .foregroundStyle(space.isCurrent || hover ? Color.primary : Color.secondary)
            // Tighter on the right, next to the divider; centred when the desktop is empty.
            .padding(.leading, 9)
            .padding(.trailing, isEmpty ? 9 : 6)
            .frame(height: TaskbarMetrics.buttonHeight)
            .background(Color.primary.opacity(hover ? 0.06 : 0))
            .contentShape(Rectangle())
            .overlay(
                MouseCatcher(
                    tooltip: tooltip,
                    onClick: onClick,
                    onHover: { hover = $0 },
                    menu: menu
                )
            )
    }

    private var tooltip: String {
        if isEmpty { return "Open an app on \(title)" }
        return space.isCurrent ? "\(title) (current)" : "Switch to \(title)"
    }

    @ViewBuilder
    private var label: some View {
        if let number = space.number {
            Text("\(number)")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        } else {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 8, weight: .bold))
        }
    }
}

// MARK: - Buttons

struct StartButton: View {
    let open: (NSView) -> Void
    let menu: () -> NSMenu
    @Environment(\.colorScheme) private var colorScheme
    @State private var hover = false
    @State private var pressed = false

    var body: some View {
        LucideIcon(.grip, size: 18, weight: 2.5, filled: true)   // filled keeps the dots solid
            .foregroundStyle(colorScheme == .dark ? Color.white : Color.primary)
            // As wide as Home and Trash; the dots sit as the house and bin do in
            // theirs, so the gaps between the three icons are even.
            .offset(x: 0.5)
            .frame(width: 30, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.09 : 0))
            )
            .scaleEffect(pressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .overlay(
                MouseCatcher(
                    // Resting the pointer on it opens the menu, so the shortcut is only for VoiceOver.
                    label: StartHotKeys.shared.homeKeyEnabled ? "Start (Home or ⌃⎋)" : "Start (⌃⎋)",
                    onClick: open,
                    onHover: { hover = $0 },
                    onPress: { pressed = $0 },
                    menu: menu,
                    onHoverView: { inside, view in StartMenuController.shared.hoverButton(inside: inside, view: view) }
                )
            )
    }
}

/// A tray button that opens one of the flyouts.
struct TrayFlyoutButton<Icon: View>: View {
    let kind: FlyoutController.Kind
    let tooltip: String
    let menu: () -> NSMenu
    /// Nil to fit what it shows, as text does, at least as wide as an icon's button.
    var width: CGFloat? = 30
    @ViewBuilder let icon: () -> Icon
    @State private var hover = false

    var body: some View {
        icon()
            .padding(.horizontal, width == nil ? 7 : 0)
            .frame(minWidth: width == nil ? 30 : nil)
            .frame(width: width, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.08 : 0))
            )
            .overlay(
                MouseCatcher(
                    // Rest the pointer on it to peek at the flyout, and click to pin
                    // it open. The tooltip is then only for VoiceOver: the flyout says more.
                    tooltip: opensOnHover ? nil : tooltip,
                    label: tooltip,
                    onClick: { view in
                        if opensOnHover {
                            FlyoutController.shared.clickHoverButton(kind, on: view.window?.screen)
                        } else {
                            FlyoutController.shared.toggle(kind, on: view.window?.screen)
                        }
                    },
                    onHover: { hover = $0 },
                    menu: menu,
                    onHoverView: opensOnHover ? { inside, view in
                        FlyoutController.shared.hoverButton(kind, inside: inside, view: view)
                    } : nil
                )
            )
    }

    private var opensOnHover: Bool { FlyoutController.hoverKinds.contains(kind) }
}

/// A number (or a dot) in a small capsule on an icon's corner.
struct CountBadge: View {
    let text: String
    var color: Color = .accentColor

    init(count: Int, color: Color = .accentColor) {
        text = count > 99 ? "99+" : "\(count)"
        self.color = color
    }

    init(text: String, color: Color = .accentColor) {
        self.text = text.count > 4 ? String(text.prefix(3)) + "…" : text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.system(size: 8.5, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
            .frame(minWidth: 13, minHeight: 13)
            .background(Capsule().fill(color))
            // A ring in the bar's color, so the badge stands clear of the icon.
            .overlay(Capsule().strokeBorder(Color(nsColor: .taskbarBackground), lineWidth: 1.5).padding(-1.5))
            .fixedSize()
    }
}

struct CalculatorButton: View {
    let menu: () -> NSMenu

    var body: some View {
        TrayFlyoutButton(kind: .calculator, tooltip: "Calculator", menu: menu) {
            LucideIcon(.calculator, size: 17)
        }
    }
}

struct StopwatchButton: View {
    @ObservedObject var stopwatches = StopwatchModel.shared
    let menu: () -> NSMenu

    var body: some View {
        let total = stopwatches.watches.count
        let running = stopwatches.runningCount
        TrayFlyoutButton(kind: .stopwatch, tooltip: tooltip(total: total, running: running), menu: menu) {
            LucideIcon(.timer, size: 17)
                .overlay(alignment: .topTrailing) {
                    if total > 0 {
                        // Green while any are running, grey when they're all paused.
                        CountBadge(count: total, color: running > 0 ? Color(nsColor: .systemGreen) : Color(nsColor: .systemGray))
                            .offset(x: 8, y: -6)
                    }
                }
        }
    }

    private func tooltip(total: Int, running: Int) -> String {
        guard total > 0 else { return "Stopwatches" }
        let paused = total - running
        var parts: [String] = []
        if running > 0 { parts.append("\(running) running") }
        if paused > 0 { parts.append("\(paused) paused") }
        return "Stopwatches: " + parts.joined(separator: ", ")
    }
}

struct TodoButton: View {
    @ObservedObject var todo = TodoModel.shared
    let menu: () -> NSMenu

    var body: some View {
        let count = todo.openCount
        TrayFlyoutButton(
            kind: .todo,
            tooltip: count == 0 ? "To Do: all done" : "To Do: \(count) task\(count == 1 ? "" : "s") left",
            menu: menu
        ) {
            LucideIcon(.circleCheck, size: 17)
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        CountBadge(count: count).offset(x: 8, y: -6)
                    }
                }
        }
    }
}

struct TaskButton: View {
    /// Rounded highlight (pinned apps, apps with no windows), or a flat fill
    /// edge to edge inside a desktop's box.
    enum Style { case card, flat }

    let item: TaskItem
    let showLabel: Bool
    let model: TaskbarModel
    var style: Style = .card
    @ObservedObject private var badges = DockBadges.shared
    @ObservedObject private var responsiveness = AppResponsiveness.shared
    @State private var hover = false
    @State private var pressed = false
    @State private var dragOver = false

    /// Space between the button's edge and its icon.
    private var inset: CGFloat { style == .flat ? 8 : 6 }

    /// "Title — App" for window buttons, so you can tell which app it belongs to.
    private var tooltip: String {
        var text = item.name == item.appName ? item.name : "\(item.name) — \(item.appName)"
        if item.isHidden { text += item.windowID == nil || item.app?.isHidden == true ? " (hidden)" : " (minimized)" }
        return text
    }

    private var fill: Double {
        if item.isActive { return hover || dragOver ? 0.14 : 0.10 }
        return hover || dragOver ? 0.06 : 0
    }

    /// For VoiceOver: the tooltip, with the badge and state.
    private func spokenLabel(badge: String?, stuck: Bool) -> String {
        var text = tooltip
        if stuck { text += ", not responding" }
        if let badge { text += Int(badge) != nil ? ", \(badge) new" : ", new" }
        if item.isActive { text += ", in front" }
        return text
    }

    var body: some View {
        let badge = badges.label(for: item)
        let glows = badges.needsAttention(item)
        // A stuck app: a grey icon, "Not Responding", and a ✕ to force quit it.
        let stuck = responsiveness.isNotResponding(item.app)
        HStack(spacing: 7) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: TaskbarMetrics.iconSize, height: TaskbarMetrics.iconSize)
                .saturation(stuck ? 0 : 1)
                .opacity(stuck ? 0.6 : 1)
                .overlay(alignment: .topTrailing) {
                    if let badge, !stuck {
                        CountBadge(text: badge, color: Color(nsColor: .systemRed))
                            .offset(x: 7, y: -5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    // No room for a label: the ✕ sits on the icon's corner.
                    if stuck, !showLabel, let app = item.app {
                        ForceQuitMark(app: app)
                            .offset(x: 6, y: 5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: badge)
            if showLabel {
                Text(stuck ? "Not Responding" : item.name)
                    .font(.system(size: 12))
                    .foregroundStyle(stuck ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if stuck { Color.clear.frame(width: 15) }   // room for the ✕
            }
        }
        .opacity(item.isHidden ? 0.55 : 1)
        .scaleEffect(pressed ? 0.94 : 1)
        .padding(.horizontal, showLabel ? inset : 0)
        .frame(minWidth: showLabel ? 40 : (style == .flat ? 34 : 26), maxWidth: showLabel ? (stuck ? 175 : 150) : (style == .flat ? 34 : 30))
        .frame(height: TaskbarMetrics.buttonHeight)
        .background {
            // Only the colour changes when an app becomes active, never the size.
            if style == .flat {
                Rectangle().fill(Color.primary.opacity(fill))
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(fill))
            }
        }
        .background {
            if glows {
                if style == .flat {
                    AttentionGlow(shape: Rectangle())
                } else {
                    AttentionGlow(shape: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
        }
        .animation(.easeOut(duration: 0.12), value: pressed)
        .animation(.easeOut(duration: 0.18), value: item.isActive)
        .overlay(
            MouseCatcher(
                // Running apps show their windows and tabs on hover instead.
                tooltip: item.app == nil ? tooltip : nil,
                label: spokenLabel(badge: badge, stuck: stuck),
                onClick: { _ in
                    PreviewController.shared.hide()
                    model.click(item)
                },
                onHover: { hover = $0 },
                onPress: { pressed = $0 },
                menu: {
                    PreviewController.shared.hide()
                    return model.menu(for: item)
                },
                onHoverView: { inside, view in PreviewController.shared.hover(item, over: view, inside: inside) },
                // Drop files to open them with the app; hold them here to bring it forward.
                onDropFiles: { model.open($0, with: item) },
                onDragHold: { model.bringForward(item) },
                onDragOver: { dragOver = $0 }
            )
        )
        .overlay(alignment: .trailing) {
            if stuck, showLabel, let app = item.app {
                ForceQuitMark(app: app)
                    .padding(.trailing, inset - 1)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: stuck)
    }
}

// MARK: - Tray

struct TrayView: View {
    @ObservedObject var model: TaskbarModel
    @ObservedObject var widgets: TrayWidgets

    var body: some View {
        HStack(spacing: 2) {
            Spacer(minLength: 0)
            if !widgets.hiddenInOrder.isEmpty {
                HiddenWidgetsButton(menu: { model.taskbarMenu() })
            }
            ForEach(widgets.shown) { widget in
                let dragged = widgets.dragging == widget
                TrayWidgetButton(widget: widget, menu: { widgets.menu(for: widget, taskbar: model.taskbarMenu()) })
                    .environment(\.trayWidget, widget)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(dragged ? 0.14 : 0))
                    )
                    .scaleEffect(dragged ? 1.08 : 1)
                    .zIndex(dragged ? 1 : 0)
            }
            ClockButton(menu: { model.taskbarMenu() })
            ShowDesktopButton(model: model)
        }
        .frame(maxHeight: .infinity)
        .animation(.easeOut(duration: 0.15), value: widgets.shown)
        .animation(.easeOut(duration: 0.12), value: widgets.dragging)
    }
}

extension EnvironmentValues {
    /// The tray widget a button belongs to, for dragging it (see TrayDrag).
    var trayWidget: TrayWidget? {
        get { self[TrayWidgetKey.self] }
        set { self[TrayWidgetKey.self] = newValue }
    }
}

private struct TrayWidgetKey: EnvironmentKey {
    static let defaultValue: TrayWidget? = nil
}

/// Dragging a widget along the tray to move it. The taskbar window passes its
/// mouse events here first (see TaskbarPanel.sendEvent): a press on a widget
/// that moves sideways becomes a drag rather than a click, and the widget
/// changes places as the pointer passes the middle of its neighbours.
@MainActor
final class TrayDrag {
    static let shared = TrayDrag()

    private weak var pressed: MouseCatcherView?
    private var start: NSPoint = .zero
    private var isDragging = false

    func press(_ event: NSEvent, in window: NSWindow) {
        finish()
        var view = window.contentView?.hitTest(event.locationInWindow)
        while let current = view, !(current is MouseCatcherView) { view = current.superview }
        guard let catcher = view as? MouseCatcherView, catcher.trayWidget != nil else { return }
        pressed = catcher
        start = event.locationInWindow
    }

    /// True while a widget is being dragged, so the event goes no further.
    func drag(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard let pressed, let widget = pressed.trayWidget else { return false }
        let point = event.locationInWindow
        if !isDragging {
            guard abs(point.x - start.x) > 4 else { return false }
            isDragging = true
            pressed.cancelClick()
            FlyoutController.shared.closeUnpinned()
            PreviewController.shared.hide()
            NSCursor.closedHand.push()
            TrayWidgets.shared.dragging = widget
        }
        guard let content = window.contentView else { return true }
        var middles: [TrayWidget: (minX: CGFloat, maxX: CGFloat)] = [:]
        Self.collect(in: content) { catcher, other in
            let frame = catcher.convert(catcher.bounds, to: nil)
            let known = middles[other]
            middles[other] = (min(known?.minX ?? frame.minX, frame.minX), max(known?.maxX ?? frame.maxX, frame.maxX))
        }
        let others = middles.filter { $0.key != widget }.map { (widget: $0.key, midX: ($0.value.minX + $0.value.maxX) / 2) }
        TrayWidgets.shared.move(widget, before: TrayWidgets.dropTarget(pointerX: point.x, others: others))
        return true
    }

    func release() { finish() }

    private func finish() {
        if isDragging {
            NSCursor.pop()
            TrayWidgets.shared.dragging = nil
        }
        isDragging = false
        pressed = nil
    }

    /// Every widget button's mouse catcher under `view`.
    private static func collect(in view: NSView, _ found: (MouseCatcherView, TrayWidget) -> Void) {
        for subview in view.subviews {
            if let catcher = subview as? MouseCatcherView, let widget = catcher.trayWidget, !catcher.isHidden {
                found(catcher, widget)
            }
            collect(in: subview, found)
        }
    }
}

/// One widget's button in the tray.
struct TrayWidgetButton: View {
    let widget: TrayWidget
    let menu: () -> NSMenu

    var body: some View {
        switch widget {
        case .todo: TodoButton(menu: menu)
        case .stopwatch: StopwatchButton(menu: menu)
        case .calculator: CalculatorButton(menu: menu)
        case .volume: VolumeButton(menu: menu)
        case .timer: CountdownButton(menu: menu)
        case .keepAwake: KeepAwakeButton(menu: menu)
        case .appearance: AppearanceButton(menu: menu)
        case .forceQuit: ForceQuitButton(menu: menu)
        case .system: SystemMonitorButton(menu: menu)
        case .weather: WeatherButton(menu: menu)
        case .screenTime: ScreenTimeButton(menu: menu)
        case .clipboard, .device, .snake, .media, .scanner:
            if let kind = FlyoutController.Kind(rawValue: widget.rawValue) {
                TrayFlyoutButton(kind: kind, tooltip: widget.name, menu: menu) {
                    LucideIcon(widget.icon, size: 17)
                }
            }
        }
    }
}

struct CountdownButton: View {
    @ObservedObject var countdown = CountdownModel.shared
    let menu: () -> NSMenu

    var body: some View {
        // Ticks while something is counting down, for the minutes on the badge.
        TimelineView(.periodic(from: .now, by: countdown.nextEnd == nil ? 3600 : 1)) { _ in
            let next = countdown.nextEnd
            TrayFlyoutButton(kind: .timer, tooltip: tooltip(next), menu: menu) {
                LucideIcon(.hourglass, size: 17)
                    .overlay(alignment: .topTrailing) {
                        if let next {
                            CountBadge(count: Int((next.left / 60).rounded(.up)), color: next.color)
                                .offset(x: 8, y: -6)
                        }
                    }
            }
        }
    }

    private func tooltip(_ next: (left: TimeInterval, color: Color)?) -> String {
        guard let next else { return "Timer & Pomodoro" }
        return "\(CountdownModel.format(next.left)) left"
    }
}

struct KeepAwakeButton: View {
    @ObservedObject var keepAwake = KeepAwakeModel.shared
    let menu: () -> NSMenu

    var body: some View {
        TrayFlyoutButton(kind: .keepAwake, tooltip: keepAwake.isOn ? "Keep Awake: on. \(keepAwake.statusText)" : "Keep Awake: off", menu: menu) {
            LucideIcon(.coffee, size: 17, filled: false)
                .foregroundStyle(keepAwake.isOn ? Color.accentColor : Color.primary)
        }
    }
}

/// Switches light and dark mode. The icon shows the mode a click switches to.
struct AppearanceButton: View {
    let menu: () -> NSMenu
    @Environment(\.colorScheme) private var colorScheme
    @State private var hover = false

    var body: some View {
        let dark = colorScheme == .dark
        LucideIcon(dark ? .sun : .moon, size: 17)
            .frame(width: 30, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.08 : 0))
            )
            .overlay(
                MouseCatcher(
                    tooltip: dark ? "Switch to light mode" : "Switch to dark mode",
                    onClick: { _ in AppearanceSwitch.toggle() },
                    onHover: { hover = $0 },
                    menu: menu
                )
            )
    }
}

struct VolumeButton: View {
    @ObservedObject var volume = VolumeModel.shared
    let menu: () -> NSMenu
    @State private var hover = false

    var body: some View {
        LucideIcon(volume.icon, size: 17)
            .frame(width: 30, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.08 : 0))
            )
            .overlay(
                MouseCatcher(
                    // Rest the pointer on it for the slider; click to pin it open.
                    label: volume.isMuted ? "Volume: muted" : "Volume: \(volume.percent)%",
                    onClick: { view in FlyoutController.shared.clickHoverButton(.volume, on: view.window?.screen) },
                    onHover: { hover = $0 },
                    menu: menu,
                    onScroll: { event in
                        // Scrolling over the icon changes the volume, up for louder.
                        var delta = event.scrollingDeltaY
                        if event.isDirectionInvertedFromDevice { delta = -delta }
                        let step = event.hasPreciseScrollingDeltas ? delta * 0.004 : delta * 0.05
                        volume.nudge(by: Float(step))
                    },
                    onHoverView: { inside, view in FlyoutController.shared.hoverButton(.volume, inside: inside, view: view) }
                )
            )
    }
}

struct ClockButton: View {
    let menu: () -> NSMenu
    @State private var hover = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 8) {
                Text(context.date.formatted(date: .omitted, time: .shortened))
                Text(context.date.formatted(date: .numeric, time: .omitted))
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .frame(height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.08 : 0))
            )
            .overlay(
                MouseCatcher(
                    // Rest the pointer on it for the calendar, which shows the full date; click to pin it.
                    label: context.date.formatted(date: .complete, time: .omitted),
                    onClick: { view in FlyoutController.shared.clickHoverButton(.calendar, on: view.window?.screen) },
                    onHover: { hover = $0 },
                    menu: menu,
                    onHoverView: { inside, view in FlyoutController.shared.hoverButton(.calendar, inside: inside, view: view) }
                )
            )
        }
    }
}

struct ShowDesktopButton: View {
    let model: TaskbarModel
    @State private var hover = false

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Color.primary.opacity(0.25))
                .frame(width: 1, height: 16)
            Rectangle()
                .fill(Color.primary.opacity(hover ? 0.12 : 0.001))
                .frame(width: 7)
        }
        .frame(maxHeight: .infinity)
        .overlay(
            MouseCatcher(
                tooltip: "Show desktop",
                onClick: { _ in model.toggleDesktop() },
                onHover: { hover = $0 },
                menu: { model.taskbarMenu() }
            )
        )
    }
}
