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
