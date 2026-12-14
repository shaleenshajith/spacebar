import AppKit
import ApplicationServices
import SwiftUI

/// Spots apps that have stopped responding (the spinning wait cursor), so
/// their taskbar buttons can say so and offer Force Quit.
///
/// Every two seconds each app is asked a trivial Accessibility question with a
/// short timeout. An app that has answered before and then goes five seconds
/// without answering counts as not responding, as Windows does. Apps that never
/// answer such questions are left alone, so they aren't mistaken for stuck ones.
@MainActor
final class AppResponsiveness: ObservableObject {
    static let shared = AppResponsiveness()

    @Published private(set) var notResponding: Set<pid_t> = []
    private var answered: Set<pid_t> = []
    private var silentSince: [pid_t: Date] = [:]
    private var timer: Timer?
    private var checking = false
    static let patience: TimeInterval = 5

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { AppResponsiveness.shared.check() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func isNotResponding(_ app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        return notResponding.contains(app.processIdentifier)
    }

    private func check() {
        guard !checking, WindowManager.isTrusted else { return }
        // The apps on the taskbar, which it has already looked up.
        let me = ProcessInfo.processInfo.processIdentifier
        let pids = Array(Set(TaskbarModel.shared.groups.flatMap(\.items).compactMap { $0.app?.processIdentifier }))
            .filter { $0 != me }
        checking = true
        DispatchQueue.global(qos: .utility).async {
            let lock = NSLock()
            var results: [pid_t: Bool] = [:]
            DispatchQueue.concurrentPerform(iterations: pids.count) { index in
                guard let answer = Self.answers(pids[index]) else { return }
                lock.lock()
                results[pids[index]] = answer
                lock.unlock()
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { AppResponsiveness.shared.apply(results, running: Set(pids)) }
            }
        }
    }

    /// True if the app answered, false if it didn't in time, nil if it can't say.
    nonisolated private static func answers(_ pid: pid_t) -> Bool? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.5)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) {
        case .success: return true
        case .cannotComplete: return false
        default: return nil
        }
    }

    private func apply(_ results: [pid_t: Bool], running: Set<pid_t>) {
        checking = false
        let now = Date()
        for (pid, answered) in results {
            if answered {
                self.answered.insert(pid)
                silentSince[pid] = nil
            } else if self.answered.contains(pid), silentSince[pid] == nil {
                silentSince[pid] = now
            }
        }
        answered.formIntersection(running)
        silentSince = silentSince.filter { running.contains($0.key) }
        let stuck = Set(silentSince.filter { now.timeIntervalSince($0.value) >= Self.patience }.keys)
        guard stuck != notResponding else { return }
        for pid in stuck.subtracting(notResponding) { TaskbarLog.write("\(Self.name(of: pid)) isn't responding") }
        for pid in notResponding.subtracting(stuck) where running.contains(pid) {
            TaskbarLog.write("\(Self.name(of: pid)) is responding again")
        }
        notResponding = stuck
    }

    private static func name(of pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
    }

    /// How long it's been stuck, for the Force Quit question.
    func stuckFor(_ app: NSRunningApplication) -> TimeInterval? {
        silentSince[app.processIdentifier].map { Date().timeIntervalSince($0) }
    }

    /// Asks first: anything unsaved in the app is lost.
    func forceQuit(_ app: NSRunningApplication) {
        let name = app.localizedName ?? "this app"
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Force quit \(name)?"
        var detail = "Anything you haven't saved in \(name) will be lost."
        if let stuck = stuckFor(app) { detail = "\(name) hasn't responded for \(formatDuration(stuck)). " + detail }
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.icon = app.icon
        alert.addButton(withTitle: "Force Quit")
        alert.addButton(withTitle: "Wait")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if app.forceTerminate() {
            TaskbarLog.write("Force quit \(name)")
        } else {
            TaskbarLog.write("Couldn't force quit \(name)")
        }
    }
}

/// The red ✕ at the end of a stuck app's button, which force quits it.
struct ForceQuitMark: View {
    let app: NSRunningApplication
    @State private var hover = false

    var body: some View {
        LucideIcon(.x, size: 9, weight: 3.5)
            .foregroundStyle(.white)
            .frame(width: 15, height: 15)
            .background(Circle().fill(Color(nsColor: .systemRed).opacity(hover ? 1 : 0.88)))
            .overlay(
                MouseCatcher(
                    tooltip: "Force Quit \(app.localizedName ?? "")…",
                    onClick: { _ in
                        PreviewController.shared.hide()
                        AppResponsiveness.shared.forceQuit(app)
                    },
                    onHover: { hover = $0 }
                )
            )
    }
}

/// The Force Quit widget: the open apps, ready to force quit, with any that
/// aren't responding first. A badge counts those.
struct ForceQuitButton: View {
    @ObservedObject var responsiveness = AppResponsiveness.shared
    let menu: () -> NSMenu

    var body: some View {
        let stuck = responsiveness.notResponding.count
        TrayFlyoutButton(kind: .forceQuit, tooltip: stuck > 0 ? "Force Quit: \(stuck) not responding" : "Force Quit", menu: menu) {
            LucideIcon(.octagonX, size: 17)
                .overlay(alignment: .topTrailing) {
                    if stuck > 0 {
                        CountBadge(count: stuck, color: Color(nsColor: .systemRed))
                            .offset(x: 8, y: -6)
                    }
                }
        }
    }
}

struct ForceQuitFlyoutView: View {
    @ObservedObject var responsiveness = AppResponsiveness.shared
    @State private var apps = ForceQuitFlyoutView.apps()

    static let width: CGFloat = 280
    private static let rowHeight: CGFloat = 28
    private static let visibleRows = 10

    static func height(apps: Int) -> CGFloat {
        36 + 1 + 8 + CGFloat(min(max(apps, 1), visibleRows)) * rowHeight + 1 + 30
    }

    /// The apps in the Dock's sense (not helpers or menu bar apps), but not Spacebar.
    static func apps() -> [NSRunningApplication] {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    var body: some View {
        // Any that aren't responding first.
        let sorted = apps.filter { responsiveness.isNotResponding($0) } + apps.filter { !responsiveness.isNotResponding($0) }
        VStack(alignment: .leading, spacing: 0) {
            FlyoutHeader(title: "Force Quit", kind: .forceQuit)
            Divider().opacity(0.6)
            ScrollView {
                VStack(spacing: 0) {
                    if sorted.isEmpty {
                        Text("No apps are open.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(height: Self.rowHeight)
                    }
                    ForEach(sorted, id: \.processIdentifier) { app in
                        ForceQuitRow(app: app, stuck: responsiveness.isNotResponding(app))
                            .frame(height: Self.rowHeight)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .scrollIndicators(sorted.count > Self.visibleRows ? .automatic : .never)
            Divider().opacity(0.6)
            Button {
                ForceQuitWindow.open()
            } label: {
                HStack {
                    Text("Force Quit Applications…")
                    Spacer()
                    Text("⌥⌘⎋").foregroundStyle(.secondary)
                }
                .font(.system(size: 11.5))
                .padding(.horizontal, 14)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .help("macOS's own Force Quit window. Spacebar chooses it from the Apple menu for you, so it needs Accessibility.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refresh() }
    }

    private func refresh() {
        apps = Self.apps()
        FlyoutController.shared.setHeight(Self.height(apps: apps.count), for: .forceQuit)
    }
}

/// An app's icon and name, and a Force Quit button that shows on hover, or all
/// the time when the app isn't responding.
private struct ForceQuitRow: View {
    let app: NSRunningApplication
    let stuck: Bool
    @State private var hover = false

    var body: some View {
        let name = app.localizedName ?? "App"
        // Finder can't be quit: forced, it starts again, so macOS says Relaunch.
        let isFinder = app.bundleIdentifier == "com.apple.finder"
        HStack(spacing: 8) {
            Group {
                if let icon = app.icon {
                    Image(nsImage: icon).resizable().interpolation(.high)
                } else {
                    Image(systemName: "app").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if stuck {
                    Label("Not responding", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .labelStyle(.titleAndIcon)
                }
            }
            Spacer(minLength: 6)
            if hover || stuck {
                Button {
                    AppResponsiveness.shared.forceQuit(app)
                } label: {
                    Text(isFinder ? "Relaunch" : "Force Quit")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 20)
                        .background(Capsule().fill(Color(nsColor: .systemRed)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(isFinder ? "Relaunch Finder" : "Force quit \(name). Anything unsaved is lost.")
            }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: isFinder ? "Relaunch" : "Force Quit") { AppResponsiveness.shared.forceQuit(app) }
    }
}

/// Opens macOS's Force Quit Applications window. A pressed ⌥⌘⎋ that doesn't
/// come from the keyboard is ignored (tried every way on macOS 27), so this
/// chooses Force Quit… from the Apple menu of the app in front, as you would,
/// through Accessibility.
@MainActor
enum ForceQuitWindow {
    static func open() {
        guard WindowManager.isTrusted else {
            TaskbarLog.write("Force Quit window: no Accessibility, asking for it")
            WindowManager.requestAccess()
            return
        }
        // The app in front has the Apple menu; Finder always does, if Spacebar is in front.
        let me = ProcessInfo.processInfo.processIdentifier
        var apps: [NSRunningApplication] = []
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != me { apps.append(front) }
        apps += NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        for app in apps where choose(in: app) {
            TaskbarLog.write("Force Quit window: chose it in \(app.localizedName ?? "?")'s Apple menu")
            return
        }
        TaskbarLog.write("Force Quit window: couldn't find Force Quit… in the Apple menu")
        NSSound.beep()
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func choose(in app: NSRunningApplication) -> Bool {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1)
        guard let bar = value(element, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let appleItem = children(bar as! AXUIElement).first,
              let appleMenu = children(appleItem).first else { return false }
        for item in children(appleMenu) where isForceQuit(item) {
            return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
        }
        return false
    }

    /// The item with ⌥⌘⎋ (not "Force Quit (app)", with ⌥⇧⌘⎋), going by the
    /// shortcut so other languages should work too; failing that, its English name.
    private static func isForceQuit(_ item: AXUIElement) -> Bool {
        let key = (value(item, kAXMenuItemCmdVirtualKeyAttribute) as? NSNumber)?.intValue
        let character = value(item, kAXMenuItemCmdCharAttribute) as? String
        let modifiers = (value(item, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue
        // Modifiers: 2 is option, on top of command; 1 would add shift.
        if key == 53 || character == "\u{1B}", modifiers == 2 { return true }
        return value(item, kAXTitleAttribute) as? String == "Force Quit…"
    }
}
