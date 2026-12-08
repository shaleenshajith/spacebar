import AppKit
import ApplicationServices

struct AppWindow {
    let element: AXUIElement
    let title: String
    let isMinimized: Bool
}

/// Window lists and window raising through the Accessibility API.
/// Everything here degrades gracefully when the permission has not been granted.
@MainActor
enum WindowManager {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that sends the user to Privacy & Security › Accessibility.
    static func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func windows(of app: NSRunningApplication) -> [AppWindow] {
        guard isTrusted else { return [] }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        guard let windows = value(of: appElement, kAXWindowsAttribute) as? [AXUIElement] else { return [] }

        return windows.compactMap { window in
            let subrole = value(of: window, kAXSubroleAttribute) as? String
            if let subrole, subrole != kAXStandardWindowSubrole, subrole != kAXDialogSubrole {
                return nil
            }
            let title = (value(of: window, kAXTitleAttribute) as? String) ?? ""
            let minimized = (value(of: window, kAXMinimizedAttribute) as? Bool) ?? false
            return AppWindow(
                element: window,
                title: title.isEmpty ? (app.localizedName ?? "Window") : title,
                isMinimized: minimized
            )
        }
    }

    /// Brings an app to the front the way clicking its taskbar button should.
    static func activate(_ app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        app.activate(options: [.activateAllWindows])

        if isTrusted {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.25)
            AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            let windows = windows(of: app)
            if let first = windows.first, windows.allSatisfy(\.isMinimized) {
                raise(first, of: app)
                return
            }
            if !windows.isEmpty { return }
        }

        // Do what the Dock does: ask Launch Services to reopen the app. This brings
        // it forward even under macOS 14+ activation rules, and lets an app with no
        // open windows restore or create one.
        if let url = app.bundleURL {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
    }

    static func raise(_ window: AppWindow, of app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        if window.isMinimized {
            AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        app.activate(options: [])
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    /// Private but long-standing: maps an Accessibility window to its window-server ID.
    private static let getWindowID: GetWindowFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: GetWindowFn.self) }

    private static var askedThisSession = false

    /// Shows the Accessibility prompt at most once per launch.
    static func requestAccessOnce() {
        guard !isTrusted, !askedThisSession else { return }
        askedThisSession = true
        requestAccess()
    }

    /// The Accessibility element for a window on the current desktop (or minimized).
    static func element(for windowID: CGWindowID, of app: NSRunningApplication) -> AXUIElement? {
        guard isTrusted, let getWindowID else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        let windows = value(of: appElement, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first { window in
            var id: CGWindowID = 0
            return getWindowID(window, &id) == .success && id == windowID
        } ?? FarWindows.cached(windowID)   // on another desktop, found earlier
    }

    /// Raises one window, identified by its window-server ID, above the app's other windows.
    static func raise(windowID: CGWindowID, of app: NSRunningApplication) {
        guard let window = element(for: windowID, of: app) else { return }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    }

    /// Minimizes one window. Returns false without Accessibility permission.
    static func minimize(windowID: CGWindowID, of app: NSRunningApplication) -> Bool {
        guard let window = element(for: windowID, of: app) else { return false }
        return AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
    }

    /// Restores a minimized window and brings it forward.
    static func restore(windowID: CGWindowID, of app: NSRunningApplication) -> Bool {
        guard let window = element(for: windowID, of: app) else { return false }
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.activate(options: [])
        return true
    }

    /// Clicks a window's close button. Returns false without Accessibility permission.
    static func close(windowID: CGWindowID, of app: NSRunningApplication) -> Bool {
        guard let window = element(for: windowID, of: app),
              let button = value(of: window, kAXCloseButtonAttribute)
        else { return false }
        return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
    }

    // MARK: Tabs and menus

    struct NativeTab {
        let element: AXUIElement
        let title: String
        let isSelected: Bool
    }

    /// A window's title as the app reports it. Only for windows on the current
    /// desktop or minimized; Accessibility can't see other desktops.
    static func title(ofWindow windowID: CGWindowID, of app: NSRunningApplication) -> String? {
        element(for: windowID, of: app).flatMap(title(of:))
    }

    nonisolated static func title(of window: AXUIElement) -> String? {
        guard let title = value(of: window, kAXTitleAttribute) as? String, !title.isEmpty else { return nil }
        return title
    }

    /// The tabs in a window's own tab bar (Finder, Terminal and other apps that use
    /// macOS tabs). Empty when the window has one tab or isn't reachable.
    static func tabs(ofWindow windowID: CGWindowID, of app: NSRunningApplication) -> [NativeTab] {
        element(for: windowID, of: app).map(tabs(in:)) ?? []
    }

    nonisolated static func tabs(in window: AXUIElement) -> [NativeTab] {
        // The tab bar sits near the top of the window's element tree.
        var level: [AXUIElement] = [window]
        for _ in 0..<2 {
            var next: [AXUIElement] = []
            for element in level {
                for child in (value(of: element, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                    if (value(of: child, kAXRoleAttribute) as? String) == kAXTabGroupRole {
                        let buttons = (value(of: child, kAXTabsAttribute) as? [AXUIElement])
                            ?? (value(of: child, kAXChildrenAttribute) as? [AXUIElement]) ?? []
                        let tabs = buttons.compactMap { button -> NativeTab? in
                            guard (value(of: button, kAXRoleAttribute) as? String) == kAXRadioButtonRole else { return nil }
                            let title = (value(of: button, kAXTitleAttribute) as? String) ?? ""
                            let selected = (value(of: button, kAXValueAttribute) as? NSNumber)?.boolValue ?? false
                            return NativeTab(element: button, title: title, isSelected: selected)
                        }
                        if tabs.count > 1 { return tabs }
                    }
                    next.append(child)
                }
            }
            level = next
        }
        return []
    }

    static func press(_ element: AXUIElement) {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    /// Finds an enabled item such as "New Tab" in the app's first few menus
    /// (the app menu, File, …), so New Tab only ever does what the app offers.
    static func menuItem(titled titles: [String], of app: NSRunningApplication) -> (element: AXUIElement, title: String)? {
        guard isTrusted else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.3)
        guard let menuBar = value(of: appElement, kAXMenuBarAttribute),
              let menus = value(of: menuBar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for title in titles {
            for menu in menus.prefix(4) {
                guard let submenu = (value(of: menu, kAXChildrenAttribute) as? [AXUIElement])?.first,
                      let items = value(of: submenu, kAXChildrenAttribute) as? [AXUIElement] else { continue }
                for item in items where (value(of: item, kAXTitleAttribute) as? String) == title {
                    let enabled = (value(of: item, kAXEnabledAttribute) as? Bool) ?? true
                    let hasSubmenu = !((value(of: item, kAXChildrenAttribute) as? [AXUIElement]) ?? []).isEmpty
                    if enabled && !hasSubmenu { return (item, title) }
                }
            }
        }
        return nil
    }

    nonisolated static func value(of element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }
}

// MARK: - Windows on other desktops

/// Accessibility lists an app's windows on the current desktop only. Its windows
/// on other desktops can still be reached by rebuilding their elements from a
/// "remote token" (the app's process ID and an element number), trying numbers
/// in turn, as window switchers such as AltTab do. Private, so it may stop working.
///
/// Each number tried is a call into the app, so search off the main thread.
/// What's found is kept, so each window is searched for once.
enum FarWindows {
    private typealias CreateFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let create: CreateFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementCreateWithRemoteToken")
        .map { unsafeBitCast($0, to: CreateFn.self) }
    private static let getWindow: GetWindowFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: GetWindowFn.self) }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: [CGWindowID: AXUIElement] = [:]
    /// Windows searched for and not found: left alone for a while.
    nonisolated(unsafe) private static var missed: [CGWindowID: Date] = [:]
    private static let retryAfter: TimeInterval = 300

    static func cached(_ windowID: CGWindowID) -> AXUIElement? {
        lock.lock(); defer { lock.unlock() }
        return found[windowID]
    }

    /// Whether finding these windows means searching, rather than what's kept.
    static func needsSearch(_ windowIDs: Set<CGWindowID>) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return windowIDs.contains { id in
            found[id] == nil && (missed[id].map { Date().timeIntervalSince($0) > retryAfter } ?? true)
        }
    }

    /// The elements for `windowIDs`, windows of the app `pid`, and how many
    /// element numbers were tried to find them.
    static func find(_ windowIDs: Set<CGWindowID>, pid: pid_t) -> (elements: [CGWindowID: AXUIElement], tried: UInt64) {
        lock.lock()
        var result = found.filter { windowIDs.contains($0.key) }
        var wanted = windowIDs.subtracting(result.keys).filter { id in
            missed[id].map { Date().timeIntervalSince($0) > retryAfter } ?? true
        }
        lock.unlock()
        guard !wanted.isEmpty, let create, let getWindow, AXIsProcessTrusted() else { return (result, 0) }

        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        token.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) })   // "coco"
        let deadline = Date().addingTimeInterval(1.5)
        var number: UInt64 = 0
        while !wanted.isEmpty, number < 20_000 {
            if number % 200 == 0, Date() > deadline { break }
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: number) { Data($0) })
            number += 1
            guard let element = create(token as CFData)?.takeRetainedValue() else { continue }
            AXUIElementSetMessagingTimeout(element, 0.1)
            var id: CGWindowID = 0
            guard getWindow(element, &id) == .success, wanted.contains(id),
                  WindowManager.value(of: element, kAXRoleAttribute) as? String == kAXWindowRole else { continue }
            result[id] = element
            wanted.remove(id)
        }

        lock.lock()
        for (id, element) in result { found[id] = element }
        for id in wanted { missed[id] = Date() }
        lock.unlock()
        return (result, number)
    }
}
