import AppKit
import SwiftUI

@MainActor
enum TaskbarMetrics {
    static let defaultHeight: CGFloat = 36
    static let buttonHeight: CGFloat = 28
    static let iconSize: CGFloat = 20
    static let trayWidth: CGFloat = 290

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
            TaskbarPress.closedStartMenu = StartMenuController.shared.isOpen
            TaskbarPress.closedFlyouts = FlyoutController.shared.unpinnedOpen
            TaskbarPress.closedLauncher = DesktopLauncher.shared.isOpen
            DesktopLauncher.shared.close()
            StartMenuController.shared.close(reason: "taskbar clicked")
            FlyoutController.shared.closeUnpinned()
            super.sendEvent(event)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            super.sendEvent(event)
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
        ZStack(alignment: .top) {
            Color(nsColor: .taskbarBackground)
            MouseCatcher(menu: { model.taskbarMenu() })

            HStack(spacing: 0) {
                if model.centered {
                    Color.clear.frame(width: TaskbarMetrics.trayWidth)
                    Spacer(minLength: 0)
                    apps.layoutPriority(1)
                    Spacer(minLength: 0)
                } else {
                    apps.layoutPriority(1)
                    Spacer(minLength: 0)
                }
                TrayView(model: model)
                    .frame(width: TaskbarMetrics.trayWidth)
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
            .frame(width: 34, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.09 : 0))
            )
            .scaleEffect(pressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .overlay(
                MouseCatcher(
                    tooltip: StartHotKeys.shared.homeKeyEnabled ? "Start (Home or ⌃⎋)" : "Start (⌃⎋)",
                    onClick: open,
                    onHover: { hover = $0 },
                    onPress: { pressed = $0 },
                    menu: menu
                )
            )
    }
}

/// A tray button that opens one of the flyouts.
struct TrayFlyoutButton<Icon: View>: View {
    let kind: FlyoutController.Kind
    let tooltip: String
    let menu: () -> NSMenu
    @ViewBuilder let icon: () -> Icon
    @State private var hover = false

    var body: some View {
        icon()
            .frame(width: 30, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.08 : 0))
            )
            .overlay(
                MouseCatcher(
                    tooltip: tooltip,
                    onClick: { view in FlyoutController.shared.toggle(kind, on: view.window?.screen) },
                    onHover: { hover = $0 },
                    menu: menu
                )
            )
    }
}

/// A number in a small capsule on a tray icon's corner.
struct CountBadge: View {
    let count: Int
    var color: Color = .accentColor

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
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
    @State private var hover = false
    @State private var pressed = false

    /// Space between the button's edge and its icon.
    private var inset: CGFloat { style == .flat ? 8 : 6 }

    /// "Title — App" for window buttons, so you can tell which app it belongs to.
    private var tooltip: String {
        var text = item.name == item.appName ? item.name : "\(item.name) — \(item.appName)"
        if item.isHidden { text += item.windowID == nil || item.app?.isHidden == true ? " (hidden)" : " (minimized)" }
        return text
    }

    private var fill: Double {
        if item.isActive { return hover ? 0.14 : 0.10 }
        return hover ? 0.06 : 0
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: TaskbarMetrics.iconSize, height: TaskbarMetrics.iconSize)
            if showLabel {
                Text(item.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
        }
        .opacity(item.isHidden ? 0.55 : 1)
        .scaleEffect(pressed ? 0.94 : 1)
        .padding(.horizontal, showLabel ? inset : 0)
        .frame(minWidth: showLabel ? 40 : (style == .flat ? 34 : 26), maxWidth: showLabel ? 150 : (style == .flat ? 34 : 30))
        .frame(height: TaskbarMetrics.buttonHeight)
        .background {
            // Only the colour changes when an app becomes active, never the size.
            if style == .flat {
                Rectangle().fill(Color.primary.opacity(fill))
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(fill))
            }
        }
        .animation(.easeOut(duration: 0.12), value: pressed)
        .animation(.easeOut(duration: 0.18), value: item.isActive)
        .overlay(
            MouseCatcher(
                // Running apps show their windows and tabs on hover instead.
                tooltip: item.app == nil ? tooltip : nil,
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
                onHoverView: { inside, view in PreviewController.shared.hover(item, over: view, inside: inside) }
            )
        )
    }
}

// MARK: - Tray

struct TrayView: View {
    @ObservedObject var model: TaskbarModel

    var body: some View {
        HStack(spacing: 2) {
            Spacer(minLength: 0)
            TodoButton(menu: { model.taskbarMenu() })
            StopwatchButton(menu: { model.taskbarMenu() })
            CalculatorButton(menu: { model.taskbarMenu() })
            VolumeButton(menu: { model.taskbarMenu() })
            ClockButton(menu: { model.taskbarMenu() })
            ShowDesktopButton(model: model)
        }
        .frame(maxHeight: .infinity)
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
                    tooltip: volume.isMuted ? "Volume: muted" : "Volume: \(volume.percent)%",
                    onClick: { view in FlyoutController.shared.toggle(.volume, on: view.window?.screen) },
                    onHover: { hover = $0 },
                    menu: menu,
                    onScroll: { event in
                        // Scrolling over the icon changes the volume, up for louder.
                        var delta = event.scrollingDeltaY
                        if event.isDirectionInvertedFromDevice { delta = -delta }
                        let step = event.hasPreciseScrollingDeltas ? delta * 0.004 : delta * 0.05
                        volume.nudge(by: Float(step))
                    }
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
                    tooltip: context.date.formatted(date: .complete, time: .omitted),
                    onClick: { view in FlyoutController.shared.toggle(.calendar, on: view.window?.screen) },
                    onHover: { hover = $0 },
                    menu: menu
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
