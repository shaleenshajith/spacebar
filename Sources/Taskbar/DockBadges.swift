import AppKit
import ApplicationServices
import SwiftUI

/// The Dock sits hidden under the taskbar, so its badges (unread mail, new
/// messages) would never be seen. This reads them from the Dock through
/// Accessibility every two seconds and shows them on the taskbar's buttons.
/// When a badge appears or its number goes up in an app you're not using, that
/// app's button glows until you switch to it, the way Windows flashes a button.
@MainActor
final class DockBadges: ObservableObject {
    static let shared = DockBadges()

    /// Badge text by app bundle path.
    @Published private(set) var labels: [String: String] = [:]
    /// Apps whose button glows.
    @Published private(set) var attention: Set<String> = []

    private var timer: Timer?
    private var reading = false
    private var hasRead = false

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { DockBadges.shared.refresh() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let path = app?.bundleURL.map(Self.key)
            MainActor.assumeIsolated {
                if let path { DockBadges.shared.attention.remove(path) }
            }
        }
        refresh()
    }

    nonisolated static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    func label(for item: TaskItem) -> String? {
        key(for: item).flatMap { labels[$0] }
    }

    func needsAttention(_ item: TaskItem) -> Bool {
        guard !item.isActive, let key = key(for: item) else { return false }
        return attention.contains(key)
    }

    private func key(for item: TaskItem) -> String? {
        (item.app?.bundleURL ?? item.url).map(Self.key)
    }

    private func refresh() {
        guard !reading, WindowManager.isTrusted else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            let found = Self.read()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { DockBadges.shared.apply(found) }
            }
        }
    }

    private func apply(_ found: [String: String]?) {
        reading = false
        guard let found else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleURL.map(Self.key)
        if hasRead {
            for (path, label) in found where path != front && Self.isNews(label, after: labels[path]) {
                attention.insert(path)
            }
        }
        // A badge cleared elsewhere (read on the phone, say) stops the glow.
        let still = attention.filter { found[$0] != nil }
        if still != attention { attention = still }
        hasRead = true
        if found != labels { labels = found }
    }

    /// A badge appeared, or its number went up.
    nonisolated static func isNews(_ label: String, after old: String?) -> Bool {
        guard let old else { return true }
        guard let new = Int(label.filter(\.isNumber)), let before = Int(old.filter(\.isNumber)) else { return false }
        return new > before
    }

    /// The Dock's items that have a badge, by app bundle path.
    nonisolated private static func read() -> [String: String]? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let lists = children(of: app) else { return nil }
        var found: [String: String] = [:]
        for list in lists {
            for item in children(of: list) ?? [] {
                var label: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &label) == .success,
                      let text = label as? String, !text.isEmpty else { continue }
                var url: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &url) == .success,
                      let url = url as? URL else { continue }
                found[key(url)] = text
            }
        }
        return found
    }

    nonisolated private static func children(of element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return nil }
        return value as? [AXUIElement]
    }
}

/// A soft orange glow behind a button whose app wants you: it pulses a few
/// times, then stays until you switch to the app.
struct AttentionGlow<S: Shape>: View {
    let shape: S
    @State private var bright = false

    var body: some View {
        shape
            .fill(Color(nsColor: .systemOrange).opacity(bright ? 0.42 : 0.16))
            .onAppear {
                withAnimation(.easeInOut(duration: 0.55).repeatCount(7, autoreverses: true)) { bright = true }
            }
    }
}
