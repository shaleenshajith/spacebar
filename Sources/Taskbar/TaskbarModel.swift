import AppKit
import ServiceManagement
import UniformTypeIdentifiers

struct PinnedApp: Codable, Hashable {
    var path: String
    var bundleID: String?
}

struct TaskItem: Identifiable {
    let id: String
    /// The label: the app's name, or for a window button the window's title.
    let name: String
    let appName: String
    let icon: NSImage
    let url: URL?
    let app: NSRunningApplication?
    let isPinned: Bool
    let isActive: Bool
    /// Dimmed: the app is hidden, or the window is minimized.
    let isHidden: Bool
    /// The desktop whose group this button is in.
    let spaceID: UInt64?
    let isOnCurrentSpace: Bool
    /// Set when the button stands for one window rather than the whole app.
    let windowID: CGWindowID?

    var isRunning: Bool { app != nil }

    var signature: String {
        "\(id)|\(app?.processIdentifier ?? 0)|\(isActive)|\(isHidden)|\(name)"
    }
}

/// The running apps that have windows on one desktop.
struct DesktopGroup: Identifiable {
    enum Kind {
        case desktop(SpaceInfo)
        /// Running apps with no windows on any desktop.
        case noWindows
        /// Every running app, used if Spaces can't be read.
        case all
    }

    let id: String
    let kind: Kind
    let items: [TaskItem]

    var space: SpaceInfo? {
        if case .desktop(let space) = kind { return space }
        return nil
    }

    var title: String {
        switch kind {
        case .desktop(let space):
            if let number = space.number { return "Desktop \(number)" }
            return items.first.map { "\($0.name) (full screen)" } ?? "Full-screen app"
        case .noWindows:
            return "No open windows"
        case .all:
            return "Apps"
        }
    }
}

@MainActor
final class TaskbarModel: ObservableObject {
    static let shared = TaskbarModel()

    /// Pinned apps that aren't running.
    @Published private(set) var launchers: [TaskItem] = []
    /// Running apps, grouped by desktop in Mission Control order.
    @Published private(set) var groups: [DesktopGroup] = []
    /// Changes whenever the buttons change; drives the animations.
    @Published private(set) var layoutVersion = 0
    @Published private(set) var pins: [PinnedApp] = []
    @Published var showLabels: Bool {
        didSet { defaults.set(showLabels, forKey: Keys.showLabels) }
    }
    @Published var centered: Bool {
        didSet { defaults.set(centered, forKey: Keys.centered) }
    }

    private enum Keys {
        static let pins = "pinnedApps"
        static let showLabels = "showLabels"
        static let centered = "centerIcons"
    }

    private let defaults = UserDefaults.standard
    private let myPID = ProcessInfo.processInfo.processIdentifier
    private var runningAppsObservation: NSKeyValueObservation?
    private var lastSignature = ""
    private var refreshScheduled = false
    /// Where each app and window was last seen, so hidden apps and minimized
    /// windows keep their desktop.
    private var lastSeenSpaces: [pid_t: Set<UInt64>] = [:]
    private var lastSeenWindowSpaces: [CGWindowID: Set<UInt64>] = [:]
    /// Whether each app (by bundle path) is made for the menu bar; see `refresh`.
    private var menuBarApps: [String: Bool] = [:]
    private var hiddenForDesktop: [NSRunningApplication] = []
    private var desktopToggledAt = Date.distantPast

    private init() {
        showLabels = defaults.object(forKey: Keys.showLabels) as? Bool ?? true
        centered = defaults.object(forKey: Keys.centered) as? Bool ?? false
        pins = loadPins()

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ]
        for name in names {
            center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
        }
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.scheduleRefresh() }
        }
        // Catches windows dragged to another desktop, and apps that become
        // regular apps only after they launch.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scheduleRefresh() }
        }
        refresh()
    }

    /// Coalesces bursts of notifications into one refresh.
    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            self.refresh()
        }
    }

    @objc private func workspaceChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.didActivateApplicationNotification:
            // Another app coming forward closes the popups. Spacebar itself can be
            // activated too (some mouse utilities do it while scrolling); ignore that.
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != myPID {
                StartMenuController.shared.close(reason: "\(app?.localizedName ?? "an app") was activated")
                FlyoutController.shared.closeUnpinned()
            }
        case NSWorkspace.didUnhideApplicationNotification:
            // The user brought something back themselves: leave "show desktop" mode.
            if Date().timeIntervalSince(desktopToggledAt) > 1 { hiddenForDesktop.removeAll() }
        default:
            break
        }
        scheduleRefresh()
    }

    // MARK: - Building the button list

    func refresh() {
        let workspace = NSWorkspace.shared
        let frontPID = workspace.frontmostApplication?.processIdentifier
        let candidates = workspace.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != myPID && !$0.isTerminated }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        let windows = Spaces.isAvailable ? Spaces.windows(of: Set(candidates.map(\.processIdentifier))) : []

        // Menu bar apps such as Tailscale turn into ordinary apps while a window
        // is open, and some stay that way after it closes, hidden. They get a
        // button only while you can see a window of theirs, or it's minimized.
        let running = candidates.filter { app in
            !Spaces.isAvailable || !isMenuBarApp(app) || hasOpenWindow(app, windows: windows)
        }

        // Running apps in button order: pinned ones in pin order, then the rest by launch time.
        // Pinned apps that aren't running become launchers at the left.
        var ordered: [NSRunningApplication] = []
        var pinnedPIDs = Set<pid_t>()
        var newLaunchers: [TaskItem] = []
        for pin in pins {
            let matches = running.filter { !pinnedPIDs.contains($0.processIdentifier) && Self.matches(pin, $0) }
            if matches.isEmpty {
                guard FileManager.default.fileExists(atPath: pin.path) else { continue }
                let url = URL(fileURLWithPath: pin.path)
                newLaunchers.append(makeItem(id: "pin:\(pin.path)", url: url, app: nil, pinned: true, frontPID: frontPID))
            } else {
                matches.forEach { pinnedPIDs.insert($0.processIdentifier) }
                ordered += matches
            }
        }
        ordered += running.filter { !pinnedPIDs.contains($0.processIdentifier) }

        let newGroups: [DesktopGroup]
        if Spaces.isAvailable {
            newGroups = groupByDesktop(ordered, windows: windows, pinnedPIDs: pinnedPIDs, frontPID: frontPID)
        } else {
            let items = ordered.map {
                makeItem(id: "pid:\($0.processIdentifier)", url: $0.bundleURL, app: $0,
                         pinned: pinnedPIDs.contains($0.processIdentifier), frontPID: frontPID)
            }
            newGroups = [DesktopGroup(id: "all", kind: .all, items: items)]
        }

        let signature = (newLaunchers.map(\.signature) + newGroups.map { group in
            "\(group.id)|\(group.space?.isCurrent ?? false)|\(group.space?.number ?? 0)|"
                + group.items.map(\.signature).joined(separator: ";")
        }).joined(separator: ",")
        if signature != lastSignature {
            lastSignature = signature
            launchers = newLaunchers
            groups = newGroups
            layoutVersion += 1
        }
    }

    /// Apps whose windows get a button each, labelled with the window's title.
    static let windowTitleApps: Set<String> = [
        "com.apple.finder", "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
        "com.brave.Browser", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
        "company.thebrowser.Browser", "com.microsoft.edgemac", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "org.chromium.Chromium",
    ]

    private func isMenuBarApp(_ app: NSRunningApplication) -> Bool {
        guard let url = app.bundleURL else { return false }
        if let known = menuBarApps[url.path] { return known }
        let isMenuBar = AppKind.isMenuBarOrBackground(Bundle(url: url)?.infoDictionary)
        menuBarApps[url.path] = isMenuBar
        return isMenuBar
    }

    private func hasOpenWindow(_ app: NSRunningApplication, windows: [SpaceWindow]) -> Bool {
        guard !app.isHidden else { return false }
        let own = windows.filter { $0.pid == app.processIdentifier }
        if own.isEmpty { return false }
        if own.contains(where: { !$0.spaces.isEmpty }) { return true }
        // On no desktop: minimized, or closed but kept for later, which only
        // Accessibility can tell apart. Without it, keep the button.
        guard WindowManager.isTrusted else { return true }
        return WindowManager.windows(of: app).contains { $0.isMinimized }
    }

    private func groupByDesktop(_ apps: [NSRunningApplication], windows allWindows: [SpaceWindow],
                                pinnedPIDs: Set<pid_t>, frontPID: pid_t?) -> [DesktopGroup] {
        let spaces = Spaces.all()
        let knownSpaces = Set(spaces.map(\.id))
        let runningPIDs = Set(apps.map(\.processIdentifier))
        let windows = allWindows.filter { runningPIDs.contains($0.pid) }
        let showTitles = Spaces.canReadTitles

        // Minimized windows and hidden apps' windows are on no desktop, so each
        // window keeps the desktop it was last seen on until it comes back.
        for window in windows where !window.spaces.isEmpty {
            lastSeenWindowSpaces[window.id] = Set(window.spaces)
        }
        let windowIDs = Set(windows.map(\.id))
        lastSeenWindowSpaces = lastSeenWindowSpaces.filter { windowIDs.contains($0.key) }

        func desktops(of window: SpaceWindow) -> Set<UInt64> {
            window.spaces.isEmpty ? (lastSeenWindowSpaces[window.id] ?? []) : Set(window.spaces)
        }

        var spacesOf: [pid_t: Set<UInt64>] = [:]
        var frontWindow: [pid_t: [UInt64: CGWindowID]] = [:]
        for window in windows {
            let found = desktops(of: window).intersection(knownSpaces)
            spacesOf[window.pid, default: []].formUnion(found)
            for space in window.spaces where frontWindow[window.pid]?[space] == nil {
                frontWindow[window.pid, default: [:]][space] = window.id
            }
        }
        for app in apps where spacesOf[app.processIdentifier]?.isEmpty ?? true {
            if let remembered = lastSeenSpaces[app.processIdentifier] {
                spacesOf[app.processIdentifier] = remembered.intersection(knownSpaces)
            }
        }
        for (pid, found) in spacesOf where !found.isEmpty { lastSeenSpaces[pid] = found }
        lastSeenSpaces = lastSeenSpaces.filter { runningPIDs.contains($0.key) }

        func appItem(_ app: NSRunningApplication, on space: SpaceInfo?) -> TaskItem {
            makeItem(id: "pid:\(app.processIdentifier)", url: app.bundleURL, app: app,
                     pinned: pinnedPIDs.contains(app.processIdentifier), frontPID: frontPID, space: space)
        }

        func windowItems(_ app: NSRunningApplication, on space: SpaceInfo) -> [TaskItem] {
            guard showTitles, let bundleID = app.bundleIdentifier, Self.windowTitleApps.contains(bundleID) else { return [] }
            let pid = app.processIdentifier
            let appName = app.localizedName ?? "App"
            return windows
                .filter { $0.pid == pid && !($0.title ?? "").isEmpty && desktops(of: $0).contains(space.id) }
                .sorted { $0.id < $1.id } // creation order, so buttons don't jump around
                .map { window in
                    TaskItem(
                        id: "win:\(window.id)",
                        name: Self.cleanTitle(window.title ?? "", appName: appName),
                        appName: appName,
                        icon: app.icon ?? IconCache.icon(for: app.bundleURL ?? URL(fileURLWithPath: "/")),
                        url: app.bundleURL,
                        app: app,
                        isPinned: pinnedPIDs.contains(pid),
                        isActive: pid == frontPID && space.isCurrent && frontWindow[pid]?[space.id] == window.id,
                        isHidden: app.isHidden || window.spaces.isEmpty,
                        spaceID: space.id,
                        isOnCurrentSpace: space.isCurrent,
                        windowID: window.id
                    )
                }
        }

        var groups: [DesktopGroup] = []
        for space in spaces {
            let members = apps.filter { spacesOf[$0.processIdentifier]?.contains(space.id) == true }
            // Every desktop keeps its place, even when empty, so switching desktops
            // never adds or removes a group. An empty one shows just its number;
            // clicking it opens an app there (DesktopLauncher).
            guard !members.isEmpty || !space.isFullScreen else { continue }
            let items = members.flatMap { app -> [TaskItem] in
                let perWindow = windowItems(app, on: space)
                return perWindow.isEmpty ? [appItem(app, on: space)] : perWindow
            }
            groups.append(DesktopGroup(id: "space:\(space.id)", kind: .desktop(space), items: items))
        }

        func item(_ app: NSRunningApplication, on space: SpaceInfo?) -> TaskItem {
            appItem(app, on: space)
        }

        let windowless = apps.filter { spacesOf[$0.processIdentifier]?.isEmpty ?? true }
        if !windowless.isEmpty {
            groups.append(DesktopGroup(id: "no-windows", kind: .noWindows, items: windowless.map { item($0, on: nil) }))
        }
        return groups
    }

    private func makeItem(id: String, url: URL?, app: NSRunningApplication?, pinned: Bool,
                          frontPID: pid_t?, space: SpaceInfo? = nil) -> TaskItem {
        let name = app?.localizedName ?? url.map(appDisplayName(for:)) ?? "App"
        let icon = app?.icon ?? url.map(IconCache.icon(for:)) ?? NSWorkspace.shared.icon(for: .application)
        return TaskItem(
            id: id,
            name: name,
            appName: name,
            icon: icon,
            url: url,
            app: app,
            isPinned: pinned,
            // Only the copy on the desktop you're looking at shows as active.
            isActive: app != nil && app?.processIdentifier == frontPID && (space?.isCurrent ?? true),
            isHidden: app?.isHidden ?? false,
            spaceID: space?.id,
            isOnCurrentSpace: space?.isCurrent ?? true,
            windowID: nil
        )
    }

    /// "Inbox - Google Chrome" → "Inbox"
    private static func cleanTitle(_ title: String, appName: String) -> String {
        for separator in [" - ", " — ", " – "] {
            if let range = title.range(of: separator + appName, options: .backwards) {
                let trimmed = String(title[..<range.lowerBound])
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return title
    }

    private static func matches(_ pin: PinnedApp, _ app: NSRunningApplication) -> Bool {
        if let id = pin.bundleID, let appID = app.bundleIdentifier, id == appID { return true }
        guard let appPath = app.bundleURL?.standardizedFileURL.path else { return false }
        return appPath == URL(fileURLWithPath: pin.path).standardizedFileURL.path
    }

    // MARK: - Pins

    private func loadPins() -> [PinnedApp] {
        if let data = defaults.data(forKey: Keys.pins),
           let saved = try? JSONDecoder().decode([PinnedApp].self, from: data) {
            return saved
        }
        return [
            "/System/Library/CoreServices/Finder.app",
            "/Applications/Safari.app",
            "/System/Applications/System Settings.app",
        ]
        .filter { FileManager.default.fileExists(atPath: $0) }
        .map { PinnedApp(path: $0, bundleID: Bundle(path: $0)?.bundleIdentifier) }
    }

    private func savePins() {
        defaults.set(try? JSONEncoder().encode(pins), forKey: Keys.pins)
        lastSignature = ""
        refresh()
    }

    private func pinIndex(for url: URL) -> Int? {
        let bundleID = Bundle(url: url)?.bundleIdentifier
        return pins.firstIndex { $0.path == url.path || (bundleID != nil && $0.bundleID == bundleID) }
    }

    func isPinned(_ url: URL) -> Bool { pinIndex(for: url) != nil }

    func pin(_ url: URL) {
        guard !isPinned(url) else { return }
        pins.append(PinnedApp(path: url.path, bundleID: Bundle(url: url)?.bundleIdentifier))
        savePins()
    }

    func unpin(_ url: URL) {
        guard let index = pinIndex(for: url) else { return }
        pins.remove(at: index)
        savePins()
    }

    func movePin(_ url: URL, by offset: Int) {
        guard let index = pinIndex(for: url), pins.indices.contains(index + offset) else { return }
        pins.swapAt(index, index + offset)
        savePins()
    }

    /// Moves a pin to where another pin is (drag and drop in the Start menu).
    func movePin(_ url: URL, before target: URL) {
        guard let from = pinIndex(for: url), let to = pinIndex(for: target), from != to else { return }
        let pin = pins.remove(at: from)
        pins.insert(pin, at: to)
        savePins()
    }

    // MARK: - Actions

    func closePopups() {
        StartMenuController.shared.close(reason: "taskbar action")
        FlyoutController.shared.closeUnpinned()
    }

    /// Files dragged over a button for a moment: bring its app or window forward,
    /// so they can be dropped into it, as on Windows. Never opens or hides anything.
    func bringForward(_ item: TaskItem) {
        guard let app = item.app, !app.isTerminated else { return }
        if item.isActive && app.isActive && !app.isHidden { return }
        click(item)
    }

    /// Files dropped on a button: open them with that app, as the Dock does.
    func open(_ files: [URL], with item: TaskItem) -> Bool {
        guard !files.isEmpty, let appURL = item.app?.bundleURL ?? item.url else { return false }
        closePopups()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(files, withApplicationAt: appURL, configuration: configuration) { _, error in
            if let error { TaskbarLog.write("Couldn't open \(files.count) file(s) with \(appURL.lastPathComponent): \(error.localizedDescription)") }
        }
        return true
    }

    func click(_ item: TaskItem) {
        closePopups()
        guard let app = item.app, !app.isTerminated else {
            if let url = item.url { launch(url) }
            return
        }
        // Like Windows: clicking what's in front puts it away.
        if item.isActive && app.isActive && !app.isHidden {
            if let windowID = item.windowID, WindowManager.minimize(windowID: windowID, of: app) { return }
            app.hide()
            return
        }
        if app.isHidden {
            WindowManager.activate(app)
            return
        }
        if let windowID = item.windowID, item.isHidden {
            // A minimized window: restore it (needs Accessibility), or let the app decide.
            if !WindowManager.restore(windowID: windowID, of: app) { WindowManager.activate(app) }
            return
        }
        if let spaceID = item.spaceID, !item.isOnCurrentSpace,
           let target = Spaces.all().first(where: { $0.id == spaceID }) {
            goToDesktop(target, then: app, window: item.windowID)
            return
        }
        if let windowID = item.windowID {
            focusWindow(windowID, of: app)
        } else {
            WindowManager.activate(app)
        }
    }

    /// Switches to a desktop (clicking its badge).
    func switchToDesktop(_ group: DesktopGroup) {
        closePopups()
        guard let space = group.space, !space.isCurrent else { return }
        goToDesktop(space, then: nil, window: nil)
    }

    /// Switches to `target`, then brings `app` (or one of its windows) forward.
    ///
    /// macOS has no public call for this. What works, tested on macOS 26:
    /// activating an app switches to its desktop, but only when it has no windows
    /// on the current one; and the ⌃← / ⌃→ shortcuts, which need Accessibility.
    private func goToDesktop(_ target: SpaceInfo, then app: NSRunningApplication?, window: CGWindowID?) {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != myPID && !$0.isHidden
        }
        let windows = Spaces.windows(of: Set(running.map(\.processIdentifier))).filter { !$0.spaces.isEmpty }
        var spacesOf: [pid_t: Set<UInt64>] = [:]
        for window in windows { spacesOf[window.pid, default: []].formUnion(window.spaces) }
        // An app with a floating window here (picture in picture) activates here.
        let floatingHere = Spaces.appsFloatingHere()

        func finish(after delay: Double) {
            guard let app else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                if let window { self?.focusWindow(window, of: app) } else { app.activate(options: [.activateAllWindows]) }
            }
        }

        // 1. The app lives only on that desktop: activating it goes there.
        if let app, spacesOf[app.processIdentifier] == [target.id], !floatingHere.contains(app.processIdentifier) {
            app.activate(options: [.activateAllWindows])
            finish(after: 0.5)
            return
        }
        // 2. Another app lives only there: use it to get there.
        if let carrier = windows.first(where: { spacesOf[$0.pid] == [target.id] && !floatingHere.contains($0.pid) }),
           let carrierApp = NSRunningApplication(processIdentifier: carrier.pid) {
            carrierApp.activate(options: [])
            finish(after: 0.5)
            return
        }
        // 3. Step there with ⌃← / ⌃→.
        let sameDisplay = Spaces.all().filter { $0.displayUUID == target.displayUUID }
        if let from = sameDisplay.firstIndex(where: \.isCurrent),
           let to = sameDisplay.firstIndex(where: { $0.id == target.id }),
           Spaces.step(by: to - from) {
            finish(after: 0.3 + 0.25 * Double(abs(to - from)))
            return
        }
        // 4. Nothing else works without Accessibility: ask once, and do what we can.
        WindowManager.requestAccessOnce()
        if let app { WindowManager.activate(app) }
    }

    /// The windows a taskbar button stands for, front to back: one window for a
    /// window button, otherwise the app's windows on that button's desktop.
    func windows(for item: TaskItem) -> [SpaceWindow] {
        guard let app = item.app else { return [] }
        let all = Spaces.windows(of: [app.processIdentifier])
        if let windowID = item.windowID { return all.filter { $0.id == windowID } }
        guard let spaceID = item.spaceID else { return all }
        return all.filter { window in
            let spaces = window.spaces.isEmpty ? (lastSeenWindowSpaces[window.id] ?? []) : Set(window.spaces)
            return spaces.contains(spaceID)
        }
    }

    /// The desktop a window is on, or was last seen on if it's minimized.
    func desktop(of window: SpaceWindow) -> UInt64? {
        window.spaces.first ?? lastSeenWindowSpaces[window.id]?.first
    }

    /// Brings one window forward: restores it if minimized, and switches
    /// desktops first if it's on another one.
    func show(windowID: CGWindowID, of app: NSRunningApplication, on spaceID: UInt64?, minimized: Bool) {
        closePopups()
        if app.isHidden { app.unhide() }
        if minimized {
            if !WindowManager.restore(windowID: windowID, of: app) { WindowManager.activate(app) }
            return
        }
        if let spaceID, let target = Spaces.all().first(where: { $0.id == spaceID }), !target.isCurrent {
            goToDesktop(target, then: app, window: windowID)
            return
        }
        focusWindow(windowID, of: app)
    }

    /// Brings one window forward on the current desktop.
    private func focusWindow(_ windowID: CGWindowID, of app: NSRunningApplication) {
        Spaces.focus(windowID: windowID, pid: app.processIdentifier)
        WindowManager.raise(windowID: windowID, of: app)
        app.activate(options: [])
    }

    func launch(_ url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { NSLog("Spacebar: could not open \(url.path): \(error.localizedDescription)") }
        }
    }

    func toggleDesktop() {
        closePopups()
        desktopToggledAt = Date()
        if !hiddenForDesktop.isEmpty {
            hiddenForDesktop.forEach { $0.unhide() }
            hiddenForDesktop.removeAll()
            return
        }
        hiddenForDesktop = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != myPID
        }
        hiddenForDesktop.forEach { $0.hide() }
    }

    // MARK: - Menus

    func menu(for item: TaskItem) -> NSMenu {
        let menu = NSMenu()

        if let app = item.app {
            if WindowManager.isTrusted {
                let windows = WindowManager.windows(of: app)
                if !windows.isEmpty {
                    menu.addItem(.sectionHeader(title: "Windows"))
                    for window in windows {
                        let title = window.title.count > 60 ? String(window.title.prefix(59)) + "…" : window.title
                        menu.addAction(title, symbol: window.isMinimized ? "minus.square" : "macwindow") {
                            WindowManager.raise(window, of: app)
                        }
                    }
                    menu.addItem(.separator())
                }
            } else {
                menu.addAction("Show Window List…", symbol: "macwindow.on.rectangle") {
                    WindowManager.requestAccess()
                }
                menu.addItem(.separator())
            }
        }

        if item.app == nil, let url = item.url {
            menu.addAction("Open \(item.name)", symbol: "arrow.up.forward.app") { self.launch(url) }
        }

        if let url = item.url {
            if item.isPinned {
                menu.addAction("Unpin from Taskbar", symbol: "pin.slash") { self.unpin(url) }
                if let index = pinIndex(for: url) {
                    if index > 0 {
                        menu.addAction("Move Left", symbol: "arrow.left") { self.movePin(url, by: -1) }
                    }
                    if index < pins.count - 1 {
                        menu.addAction("Move Right", symbol: "arrow.right") { self.movePin(url, by: 1) }
                    }
                }
            } else {
                menu.addAction("Pin to Taskbar", symbol: "pin") { self.pin(url) }
            }
            menu.addAction("Show in Finder", symbol: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }

        if let app = item.app, let sendTo = sendToMenu(for: item, app: app) {
            menu.addItem(.separator())
            menu.addItem(sendTo)
        }

        if let app = item.app {
            menu.addItem(.separator())
            if let windowID = item.windowID {
                menu.addAction("Close Window", symbol: "xmark.square") {
                    if !WindowManager.close(windowID: windowID, of: app) {
                        WindowManager.requestAccessOnce()
                    }
                }
            }
            if app.isHidden {
                menu.addAction("Show", symbol: "eye") { WindowManager.activate(app) }
            } else {
                menu.addAction("Hide \(item.appName)", symbol: "eye.slash") { _ = app.hide() }
            }
            if AppResponsiveness.shared.isNotResponding(app) {
                menu.addAction("Force Quit \(item.appName)…", symbol: "xmark.octagon") { AppResponsiveness.shared.forceQuit(app) }
            } else {
                menu.addAction("Quit \(item.appName)", symbol: "xmark") { _ = app.terminate() }
                // Hold Option for Force Quit, as in the Dock.
                let force = menu.addAction("Force Quit \(item.appName)…", symbol: "xmark.octagon") { AppResponsiveness.shared.forceQuit(app) }
                force.isAlternate = true
                force.keyEquivalentModifierMask = .option
            }
        }
        return menu
    }

    /// "Send to" › Desktop 1, 2, …: moves this button's windows to another desktop
    /// on the same display (see DesktopMover).
    private func sendToMenu(for item: TaskItem, app: NSRunningApplication) -> NSMenuItem? {
        guard let spaceID = item.spaceID,
              let source = Spaces.all().first(where: { $0.id == spaceID }), !source.isFullScreen else { return nil }
        let windowIDs = windows(for: item).filter { !$0.spaces.isEmpty }.map(\.id)   // not minimized
        let targets = DesktopMover.targets(from: source)
        guard !windowIDs.isEmpty, !targets.isEmpty else { return nil }

        let submenu = NSMenu()
        for target in targets {
            guard let number = target.number else { continue }
            submenu.addAction("Desktop \(number)") {
                DesktopMover.send(windowIDs, of: app, from: source, to: target)
            }
        }
        let parent = NSMenuItem(title: item.windowID == nil && windowIDs.count > 1 ? "Send Windows to" : "Send to", action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "rectangle.portrait.and.arrow.right", accessibilityDescription: nil)
        parent.submenu = submenu
        return parent
    }

    /// Right-click on an empty part of the taskbar.
    func taskbarMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addAction("Show App Names", checked: showLabels) { self.showLabels.toggle() }
        menu.addAction("Center Taskbar Icons", checked: centered) { self.centered.toggle() }
        menu.addItem(.separator())
        let reserving = DockReserve.isEnabled
        menu.addAction("Keep Windows Above the Taskbar", checked: reserving) {
            DockReserve.setEnabled(!reserving)
        }
        let homeKey = StartHotKeys.shared.homeKeyEnabled
        menu.addAction("Home Key Opens Start", checked: homeKey) {
            StartHotKeys.shared.setHomeKeyEnabled(!homeKey)
        }
        menu.addAction("Choose Home Folder…") { HomeFolder.shared.choose() }
        menu.addAction("Open at Login", checked: launchesAtLogin) { self.toggleLaunchAtLogin() }
        if !WindowManager.isTrusted || !Spaces.canReadTitles {
            menu.addItem(.separator())
        }
        if !WindowManager.isTrusted {
            menu.addAction("Enable Window Lists…") { WindowManager.requestAccess() }
        }
        if !Spaces.canReadTitles {
            menu.addAction("Show Tab & Window Titles…") { self.requestTitleAccess() }
        }
        menu.addItem(.separator())
        menu.addAction("Spacebar Settings…", symbol: "gearshape") { SpacebarWindows.shared.showSettings() }
        menu.addAction("Add or Remove Widgets…", symbol: "square.grid.2x2") { SpacebarWindows.shared.showSettings(.widgets) }
        menu.addAction("About Spacebar", symbol: "info.circle") { SpacebarWindows.shared.showAbout() }
        menu.addAction("Check for Updates…", symbol: "arrow.down.circle") { Updater.shared.checkNow() }
        menu.addItem(.separator())
        menu.addAction("Restart Spacebar") { self.restartTaskbar() }
        menu.addAction("Quit Spacebar") {
            // Give the Dock back its own settings on the way out.
            DockReserve.restoreIfReserved()
            NSApp.terminate(nil)
        }
        return menu
    }

    /// Right-click on the Start button: quick links, like Windows' Win+X menu.
    func startButtonMenu() -> NSMenu {
        let menu = NSMenu()
        let tools: [(String, String, String)] = [
            ("Activity Monitor", "/System/Applications/Utilities/Activity Monitor.app", "waveform.path.ecg"),
            ("Disk Utility", "/System/Applications/Utilities/Disk Utility.app", "internaldrive"),
            ("Terminal", "/System/Applications/Utilities/Terminal.app", "terminal"),
            ("System Settings", "/System/Applications/System Settings.app", "gearshape"),
            ("Finder", "/System/Library/CoreServices/Finder.app", "folder"),
        ]
        for (title, path, symbol) in tools where FileManager.default.fileExists(atPath: path) {
            menu.addAction(title, symbol: symbol) { self.launch(URL(fileURLWithPath: path)) }
        }
        menu.addItem(.separator())
        Power.addItems(to: menu)
        return menu
    }

    // MARK: - System settings

    /// Window titles (browser tabs, Finder folders) are only shared with apps
    /// allowed to record the screen. Spacebar reads the titles and nothing else.
    func requestTitleAccess() {
        let askedKey = "askedForScreenRecording"
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Show tab and window titles?"
        alert.informativeText = """
            macOS only tells apps the titles of other apps' windows, such as browser tabs and Finder folders, \
            if they're allowed under Screen & System Audio Recording. Spacebar reads the titles only; it never records the screen.

            Turn on Spacebar in that list, then choose Quit & Reopen when macOS asks.
            """
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        if !UserDefaults.standard.bool(forKey: askedKey) {
            // The first request shows macOS's own prompt and adds Spacebar to the list.
            UserDefaults.standard.set(true, forKey: askedKey)
            if CGRequestScreenCaptureAccess() { scheduleRefresh() }
            return
        }
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Quits and opens Spacebar again, leaving the Dock as it is.
    func restartTaskbar() {
        relaunchSpacebar()
    }

    var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    var loginItemStatus: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "on"
        case .notRegistered: return "off"
        case .requiresApproval: return "waiting for approval in System Settings"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }

    func toggleLaunchAtLogin() {
        do {
            if launchesAtLogin {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login item"
            alert.informativeText = error.localizedDescription
                + "\n\nThis works when Spacebar is run as Spacebar.app (see build.sh)."
            alert.runModal()
        }
    }
}
