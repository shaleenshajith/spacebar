import AppKit
import SwiftUI

// MARK: - Browser tabs through AppleScript

/// Safari and Chromium browsers (Chrome, Brave, Edge, Vivaldi) list, switch,
/// close and open tabs through AppleScript. macOS asks once per browser
/// whether Spacebar may do this.
enum BrowserScripting {
    enum Family: Sendable { case chromium, safari }

    struct Tab: Sendable {
        let title: String
        let url: String?
    }

    struct Window: Sendable {
        /// Text: Chrome and Brave give text IDs, Safari numbers.
        let id: String
        let bounds: CGRect
        /// 1-based, as AppleScript counts.
        let activeIndex: Int
        let tabs: [Tab]

        var activeTitle: String {
            tabs.indices.contains(activeIndex - 1) ? tabs[activeIndex - 1].title : ""
        }
    }

    enum Failure: Error, Sendable { case notAllowed, failed }

    static func family(of bundleID: String?) -> Family? {
        guard let bundleID else { return nil }
        if bundleID == "com.apple.Safari" || bundleID == "com.apple.SafariTechnologyPreview" { return .safari }
        let chromium = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "org.chromium.Chromium"]
        return chromium.contains { bundleID == $0 || bundleID.hasPrefix($0 + ".") } ? .chromium : nil
    }

    /// One JavaScript for Automation script for every command; the browser is
    /// named by bundle ID, so it works for all of them.
    private static let script = """
    function run(argv) {
      const [bundle, family, command, wid, tab] = argv;
      const app = Application(bundle);
      const safari = family === "safari";
      if (command === "list") {
        const out = [];
        for (const w of app.windows()) {
          try {
            const b = w.bounds();
            const tabs = w.tabs;
            out.push({
              id: String(w.id()), x: b.x, y: b.y, w: b.width, h: b.height,
              active: safari ? w.currentTab.index() : w.activeTabIndex(),
              titles: safari ? tabs.name() : tabs.title(),
              urls: tabs.url()
            });
          } catch (e) {
            out.push({ error: String(e) });
          }
        }
        return JSON.stringify(out);
      }
      if (command === "probe") {
        const r = {};
        for (const [key, read] of [["running", () => app.running()], ["name", () => app.name()],
                                   ["count", () => app.windows.length], ["ids", () => app.windows.id()],
                                   ["lookup", () => app.windows.byId(String(app.windows.id()[0])).exists()]]) {
          try { r[key] = read(); } catch (e) { r[key] = "error: " + String(e); }
        }
        return JSON.stringify(r);
      }
      // Window IDs come back as text; Safari's are numbers, Chromium's text.
      let w = null;
      for (const id of wid ? [wid, Number(wid)] : []) {
        try { const found = app.windows.byId(id); if (found.exists()) { w = found; break; } } catch (e) {}
      }
      if (wid && !w) { throw new Error("no window with id " + wid); }
      const t = Number(tab);
      if (command === "select") {
        if (safari) { w.currentTab = w.tabs[t - 1]; } else { w.activeTabIndex = t; }
        w.index = 1;
      } else if (command === "close-tab") {
        w.tabs[t - 1].close();
      } else if (command === "close-window") {
        w.close();
      } else if (command === "new-tab") {
        if (!w) {
          if (safari) { app.Document().make(); } else { app.Window().make(); }
        } else {
          const created = app.Tab();
          w.tabs.push(created);
          if (safari) { w.currentTab = created; }
          w.index = 1;
        }
      }
      return "ok";
    }
    """

    /// Runs osascript. Call off the main thread: the first time, it waits for
    /// the user to answer macOS's permission prompt.
    private static func run(_ arguments: [String]) -> Result<String, Failure> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script] + arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { return .failure(.failed) }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let notAllowed = errorText.contains("-1743") || errorText.localizedCaseInsensitiveContains("not authorized")
            if !notAllowed { TaskbarLog.write("Browser script failed: \(errorText.prefix(200))") }
            return .failure(notAllowed ? .notAllowed : .failed)
        }
        return .success(String(decoding: data, as: UTF8.self))
    }

    private static func arguments(_ bundleID: String, _ family: Family, _ command: String, _ windowID: String? = nil, _ tab: Int? = nil) -> [String] {
        [bundleID, family == .safari ? "safari" : "chromium", command, windowID ?? "", tab.map(String.init) ?? ""]
    }

    static func windows(bundleID: String, family: Family) -> Result<[Window], Failure> {
        run(arguments(bundleID, family, "list")).flatMap { text in
            guard let parsed = parseWindows(text) else { return .failure(.failed) }
            // A window the script couldn't read: say why, once.
            if let error = parsed.errors.first {
                TaskbarLog.write("Browser script couldn't read a \(bundleID) window: \(error.prefix(200))")
            }
            return .success(parsed.windows)
        }
    }

    /// The "list" script's JSON: the windows it read, and why any couldn't be.
    static func parseWindows(_ text: String) -> (windows: [Window], errors: [String])? {
        guard let data = text.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        let errors = list.compactMap { $0["error"] as? String }
        return (list.compactMap { entry in
            guard let id = entry["id"] as? String ?? (entry["id"] as? NSNumber)?.stringValue else { return nil }
            func number(_ key: String) -> CGFloat { CGFloat((entry[key] as? NSNumber)?.doubleValue ?? 0) }
            let titles = entry["titles"] as? [Any] ?? []
            let urls = entry["urls"] as? [Any] ?? []
            let tabs = titles.indices.map { index in
                Tab(title: titles[index] as? String ?? "",
                    url: urls.indices.contains(index) ? urls[index] as? String : nil)
            }
            return Window(
                id: id,
                bounds: CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h")),
                activeIndex: (entry["active"] as? NSNumber)?.intValue ?? 1,
                tabs: tabs
            )
        }, errors)
    }

    /// Pairs the browser's windows with the window server's (by index) by
    /// position and size, using the title to tell apart windows that are the
    /// same size. If nothing lines up but the counts match, pairs them in order.
    static func pair(_ browserWindows: [Window], with windows: [(bounds: CGRect, title: String?)]) -> [Int: Window] {
        var unused = browserWindows
        func close(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4
        }
        var pairs: [Int: Window] = [:]
        for (index, window) in windows.enumerated() {
            let candidates = unused.indices.filter { close(unused[$0].bounds, window.bounds) }
            var pick = candidates.first
            if candidates.count > 1, let title = window.title, !title.isEmpty {
                pick = candidates.first { let active = unused[$0].activeTitle; return !active.isEmpty && title.hasPrefix(active) } ?? pick
            }
            if let pick { pairs[index] = unused.remove(at: pick) }
        }
        if pairs.isEmpty && unused.count == windows.count {
            for index in windows.indices { pairs[index] = unused[index] }
        }
        return pairs
    }

    /// For `--check-tabs`: what the browser answers, step by step.
    static func probe(bundleID: String, family: Family) -> String {
        switch run(arguments(bundleID, family, "probe")) {
        case .success(let text): return text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .failure(let failure): return "\(failure)"
        }
    }

    static func select(bundleID: String, family: Family, windowID: String, tab: Int) -> Bool {
        if case .success = run(arguments(bundleID, family, "select", windowID, tab)) { return true }
        return false
    }

    static func closeTab(bundleID: String, family: Family, windowID: String, tab: Int) {
        _ = run(arguments(bundleID, family, "close-tab", windowID, tab))
    }

    static func closeWindow(bundleID: String, family: Family, windowID: String) {
        _ = run(arguments(bundleID, family, "close-window", windowID))
    }

    /// A new tab in that window, or a new window if there's none.
    static func newTab(bundleID: String, family: Family, windowID: String?) {
        _ = run(arguments(bundleID, family, "new-tab", windowID))
    }
}

// MARK: - What the preview shows

struct PreviewTab: Identifiable {
    enum Source {
        case browser(windowID: String, index: Int)
        case native(AXUIElement)
    }

    let id: String
    let title: String
    /// The site, for browser tabs.
    let detail: String?
    let isActive: Bool
    let source: Source
    /// The site's icon, for browser tabs (see `Favicons`).
    var icon: NSImage? = nil
}

struct PreviewWindow: Identifiable {
    let id: CGWindowID
    var title: String
    let windowTitle: String?
    let bounds: CGRect
    let isMinimized: Bool
    let spaceID: UInt64?
    /// Accessibility can only reach windows on this desktop, and minimized ones.
    var isReachable: Bool
    var browserWindowID: String?
    var tabs: [PreviewTab] = []

    var canClose: Bool { browserWindowID != nil || isReachable }
}

@MainActor
final class PreviewState: ObservableObject {
    enum Notice {
        case needsAutomation(appName: String, bundleID: String)
        case needsAccessibility
    }

    let item: TaskItem
    let app: NSRunningApplication
    let family: BrowserScripting.Family?
    let desktopTitle: String?
    @Published var windows: [PreviewWindow] = []
    @Published var loadingTabs = false
    @Published var notice: Notice?
    /// "New Tab" or "New Window", when the app has one.
    @Published var newItemTitle: String?

    init(item: TaskItem, app: NSRunningApplication) {
        self.item = item
        self.app = app
        family = BrowserScripting.family(of: app.bundleIdentifier)
        if let spaceID = item.spaceID, let space = Spaces.all().first(where: { $0.id == spaceID }) {
            desktopTitle = space.number.map { "Desktop \($0)" } ?? "Full screen"
        } else {
            desktopTitle = nil
        }
    }

    var appName: String { item.appName }
}

// MARK: - Layout

/// Fixed row heights, so the panel can be sized to fit before it's drawn.
enum PreviewLayout {
    static let width: CGFloat = 320
    static let header: CGFloat = 34
    static let windowRow: CGFloat = 28
    static let tabRow: CGFloat = 36
    static let groupGap: CGFloat = 4
    static let noticeRow: CGFloat = 40
    static let messageRow: CGFloat = 30
    static let footer: CGFloat = 33
    static let listPadding: CGFloat = 6
    static let maxListHeight: CGFloat = 420

    @MainActor
    static func showsHeader(_ window: PreviewWindow, in state: PreviewState) -> Bool {
        state.windows.count > 1 || window.tabs.isEmpty
    }

    @MainActor
    static func listHeight(_ state: PreviewState) -> CGFloat {
        var height = listPadding * 2
        if state.windows.isEmpty { height += messageRow }
        for (index, window) in state.windows.enumerated() {
            if index > 0 { height += groupGap }
            if showsHeader(window, in: state) { height += windowRow }
            height += CGFloat(window.tabs.count) * tabRow
        }
        if state.loadingTabs { height += messageRow }
        if state.notice != nil { height += noticeRow }
        return height
    }

    @MainActor
    static func height(_ state: PreviewState) -> CGFloat {
        header + 1 + min(listHeight(state), maxListHeight) + (state.newItemTitle == nil ? 0 : footer)
    }
}

// MARK: - Controller

final class PreviewPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true             // must come before `level`, it resets the level
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
    }

    // Never takes the keyboard: whatever you're typing in keeps it.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Hovering over a running app's taskbar button shows its windows and tabs above it.
@MainActor
final class PreviewController {
    static let shared = PreviewController()

    private var panel: PreviewPanel?
    private var state: PreviewState?
    private var showWork: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?
    /// Browsers that said no to AppleScript this session; asked again after Open Settings.
    private var notAllowed: Set<String> = []
    private var newItemCache: [pid_t: (title: String?, at: Date)] = [:]
    /// Set by `--check-tabs`: log what's found for every app, not only failures.
    private var verbose = false
    private var checking: [PreviewState] = []

    /// `--check-tabs`: logs what the hover list finds for each app on the taskbar,
    /// to see why an app's tabs don't show.
    func checkTabs() {
        verbose = true
        var seen = Set<String>()
        for item in TaskbarModel.shared.groups.flatMap(\.items) {
            guard let app = item.app, !app.isTerminated, seen.insert(item.id).inserted else { continue }
            let state = PreviewState(item: item, app: app)
            checking.append(state)   // kept until its tabs arrive
            load(state)
        }
        TaskbarLog.write("Tabs check: \(checking.count) app button(s); floating here (picture in picture): "
            + Spaces.appsFloatingHere().compactMap { NSRunningApplication(processIdentifier: $0)?.localizedName }.joined(separator: ", "))
        let browsers = Set(checking.compactMap { state in state.family.flatMap { family in state.app.bundleIdentifier.map { "\($0)|\(family == .safari ? "s" : "c")" } } })
        DispatchQueue.global(qos: .userInitiated).async {
            for entry in browsers {
                let parts = entry.split(separator: "|").map(String.init)
                let answer = BrowserScripting.probe(bundleID: parts[0], family: parts[1] == "s" ? .safari : .chromium)
                TaskbarLog.write("Tabs probe \(parts[0]): \(answer)")
            }
        }
    }

    private static func describe(_ rect: CGRect) -> String {
        "(\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))×\(Int(rect.height)))"
    }

    // MARK: Hover

    func hover(_ item: TaskItem, over view: NSView, inside: Bool) {
        guard inside else {
            showWork?.cancel()
            showWork = nil
            scheduleHide()
            return
        }
        cancelHide()
        guard item.app != nil, !StartMenuController.shared.isOpen, NSEvent.pressedMouseButtons == 0 else {
            scheduleHide()
            return
        }
        if let state, state.item.id == item.id, panel != nil { return }
        showWork?.cancel()
        // Moving along the bar while one is open switches straight away.
        let delay = panel == nil ? 0.5 : 0.05
        let work = DispatchWorkItem { [weak self, weak view] in
            guard let self, let view, view.window != nil else { return }
            self.show(item, over: view)
        }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func pointerInPanel(_ inside: Bool) {
        if inside { cancelHide() } else { scheduleHide() }
    }

    func hide() {
        showWork?.cancel()
        showWork = nil
        cancelHide()
        guard let panel else { return }
        self.panel = nil
        state = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.08
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func cancelHide() {
        hideWork?.cancel()
        hideWork = nil
    }

    // MARK: Showing

    private func show(_ item: TaskItem, over view: NSView) {
        guard let app = item.app, !app.isTerminated, let window = view.window, let screen = window.screen else { return }
        let state = PreviewState(item: item, app: app)
        load(state)
        self.state = state

        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        let size = NSSize(width: PreviewLayout.width, height: PreviewLayout.height(state))
        let gap: CGFloat = 6
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + gap), screen.frame.maxX - size.width - gap)
        let frame = NSRect(x: x, y: screen.frame.minY + TaskbarMetrics.height(for: screen) + gap,
                           width: size.width, height: size.height)

        let host = FirstMouseHostingView(rootView: PreviewView(state: state, controller: self))
        host.sizingOptions = []
        if let panel {
            panel.contentView = host
            panel.setFrame(frame, display: true)
        } else {
            let panel = PreviewPanel(frame: frame)
            panel.contentView = host
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
            self.panel = panel
        }
    }

    /// Fits the panel to its rows, keeping its bottom edge where it is.
    private func resize() {
        guard let panel, let state else { return }
        var frame = panel.frame
        frame.size.height = PreviewLayout.height(state)
        panel.setFrame(frame, display: true, animate: false)
    }

    /// Windows come from the window server, which sees every desktop. Titles come
    /// from there too (with Screen Recording) or from Accessibility. Tabs come
    /// from AppleScript for browsers, and from Accessibility for apps with macOS tabs.
    private func load(_ state: PreviewState) {
        let app = state.app
        let model = TaskbarModel.shared
        let trusted = WindowManager.isTrusted
        let currentSpaces = Set(Spaces.all().filter(\.isCurrent).map(\.id))

        var untitled = 0
        state.windows = model.windows(for: state.item).map { window in
            let minimized = window.spaces.isEmpty
            let space = model.desktop(of: window)
            let reachable = trusted && (minimized || space.map(currentSpaces.contains) == true)
            var title = window.title ?? ""
            if title.isEmpty, reachable { title = WindowManager.title(ofWindow: window.id, of: app) ?? "" }
            var tabs: [PreviewTab] = []
            if state.family == nil, reachable {
                tabs = WindowManager.tabs(ofWindow: window.id, of: app).enumerated().map { index, tab in
                    PreviewTab(id: "ax:\(window.id):\(index)", title: tab.title.isEmpty ? "Tab \(index + 1)" : tab.title,
                               detail: nil, isActive: tab.isSelected, source: .native(tab.element))
                }
            }
            if title.isEmpty { untitled += 1 }
            return PreviewWindow(id: window.id, title: title, windowTitle: window.title, bounds: window.bounds,
                                 isMinimized: minimized, spaceID: space, isReachable: reachable, tabs: tabs)
        }
        if untitled > 0 {
            var number = 0
            for index in state.windows.indices where state.windows[index].title.isEmpty {
                number += 1
                state.windows[index].title = untitled == 1 ? state.appName : "\(state.appName) – window \(number)"
            }
        }

        if state.family != nil {
            state.newItemTitle = "New Tab"
        } else if let cached = newItemCache[app.processIdentifier], Date().timeIntervalSince(cached.at) < 30 {
            state.newItemTitle = cached.title
        } else {
            let title = WindowManager.menuItem(titled: ["New Tab", "New Window"], of: app)?.title
            newItemCache[app.processIdentifier] = (title, Date())
            state.newItemTitle = title
        }

        // Windows on other desktops: Accessibility needs a slower search to reach them.
        if state.family == nil, trusted, !Self.drawsOwnTabs(app) {
            let far = Set(state.windows.filter { !$0.isReachable }.map(\.id))
            if !far.isEmpty { fetchFarWindows(state, ids: far) }
        }

        if verbose {
            let reachable = state.windows.filter(\.isReachable).count
            TaskbarLog.write("Tabs: \(state.appName) (\(app.bundleIdentifier ?? "?")): \(state.windows.count) window(s), "
                + "\(reachable) reachable; " + (state.family == nil
                    ? "macOS tabs per window: \(state.windows.map(\.tabs.count))"
                    : "a browser, asking it through AppleScript"))
        }
        if !trusted && state.family == nil { state.notice = .needsAccessibility }
        if let family = state.family, let bundleID = app.bundleIdentifier, !state.windows.isEmpty {
            if notAllowed.contains(bundleID) {
                state.notice = .needsAutomation(appName: state.appName, bundleID: bundleID)
            } else {
                fetchTabs(state, bundleID: bundleID, family: family)
            }
        }
    }

    /// Electron apps (Slack, VS Code, Notion…) draw their own tabs, which
    /// Accessibility can't see: no point searching their windows.
    private static func drawsOwnTabs(_ app: NSRunningApplication) -> Bool {
        guard let url = app.bundleURL else { return false }
        return FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
    }

    private nonisolated static func readFarWindows(_ elements: [CGWindowID: AXUIElement]) -> [CGWindowID: (title: String?, tabs: [WindowManager.NativeTab])] {
        elements.mapValues { (WindowManager.title(of: $0), WindowManager.tabs(in: $0)) }
    }

    /// Titles and macOS tabs of windows on other desktops, through `FarWindows`.
    private func fetchFarWindows(_ state: PreviewState, ids: Set<CGWindowID>) {
        let pid = state.app.processIdentifier
        let verbose = self.verbose
        let read = Self.readFarWindows
        func apply(_ found: [CGWindowID: (title: String?, tabs: [WindowManager.NativeTab])], to state: PreviewState) {
            for index in state.windows.indices {
                guard let entry = found[state.windows[index].id] else { continue }
                let id = state.windows[index].id
                state.windows[index].isReachable = true
                if state.windows[index].windowTitle?.isEmpty ?? true, let title = entry.title {
                    state.windows[index].title = title
                }
                state.windows[index].tabs = entry.tabs.enumerated().map { offset, tab in
                    PreviewTab(id: "ax:\(id):\(offset)", title: tab.title.isEmpty ? "Tab \(offset + 1)" : tab.title,
                               detail: nil, isActive: tab.isSelected, source: .native(tab.element))
                }
            }
        }

        // Found before (or not found lately): no search, so no waiting.
        guard FarWindows.needsSearch(ids) else {
            apply(read(FarWindows.find(ids, pid: pid).elements), to: state)
            return
        }
        state.loadingTabs = true
        DispatchQueue.global(qos: .userInitiated).async {
            let started = Date()
            let (elements, tried) = FarWindows.find(ids, pid: pid)
            let found = read(elements)
            let seconds = Date().timeIntervalSince(started)
            DispatchQueue.main.async { [weak self, weak state] in
                guard let self, let state else { return }
                state.loadingTabs = false
                apply(found, to: state)
                if verbose {
                    TaskbarLog.write("Tabs: \(state.appName): found \(found.count) of \(ids.count) window(s) on other desktops "
                        + "(\(tried) element(s) tried, \(String(format: "%.2f", seconds)) s); macOS tabs per window: "
                        + "\(state.windows.filter { ids.contains($0.id) }.map(\.tabs.count))")
                }
                self.checking.removeAll { $0 === state }
                if state === self.state { self.resize() }
            }
        }
    }

    private func fetchTabs(_ state: PreviewState, bundleID: String, family: BrowserScripting.Family) {
        state.loadingTabs = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = BrowserScripting.windows(bundleID: bundleID, family: family)
            let urls = (try? result.get())?.flatMap { $0.tabs.compactMap(\.url) } ?? []
            let icons = Favicons.icons(for: urls, bundleID: bundleID)
            DispatchQueue.main.async { [weak self, weak state] in
                guard let self, let state else { return }
                state.loadingTabs = false
                switch result {
                case .success(let browserWindows):
                    let paired = Self.attach(browserWindows, icons: icons, to: state)
                    if self.verbose {
                        TaskbarLog.write("Tabs: \(state.appName): site icons for \(Set(urls).filter { icons[$0] != nil }.count) of \(Set(urls).count) tab address(es)")
                    }
                    if self.verbose || paired < state.windows.count {
                        var line = "Tabs: \(state.appName): AppleScript sees \(browserWindows.count) window(s) with "
                            + "\(browserWindows.map(\.tabs.count)) tab(s); paired \(paired) of \(state.windows.count)"
                        if paired < state.windows.count {
                            line += "; window server: \(state.windows.map { Self.describe($0.bounds) }.joined(separator: " "))"
                                + "; AppleScript: \(browserWindows.map { Self.describe($0.bounds) }.joined(separator: " "))"
                        }
                        TaskbarLog.write(line)
                    }
                case .failure(.notAllowed):
                    TaskbarLog.write("Tabs: \(state.appName) didn't let Spacebar use AppleScript (Privacy & Security › Automation)")
                    self.notAllowed.insert(bundleID)
                    state.notice = .needsAutomation(appName: state.appName, bundleID: bundleID)
                case .failure:
                    TaskbarLog.write("Tabs: \(state.appName): AppleScript failed")
                }
                self.checking.removeAll { $0 === state }
                if state === self.state { self.resize() }
            }
        }
    }

    /// Pairs the browser's windows with the window server's by position and size,
    /// using the title to tell apart windows that are the same size.
    @discardableResult
    private static func attach(_ browserWindows: [BrowserScripting.Window], icons: [String: Data] = [:], to state: PreviewState) -> Int {
        let pairs = BrowserScripting.pair(browserWindows, with: state.windows.map { ($0.bounds, $0.windowTitle) })
        for (index, browserWindow) in pairs {
            state.windows[index].browserWindowID = browserWindow.id
            state.windows[index].tabs = browserWindow.tabs.enumerated().map { offset, tab in
                PreviewTab(
                    id: "tab:\(browserWindow.id):\(offset)",
                    title: tab.title.isEmpty ? (tab.url ?? "New Tab") : tab.title,
                    detail: tab.url.flatMap { URL(string: $0)?.host() }.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 },
                    isActive: offset + 1 == browserWindow.activeIndex,
                    source: .browser(windowID: browserWindow.id, index: offset + 1),
                    icon: tab.url.flatMap { icons[$0] }.flatMap(NSImage.init(data:))
                )
            }
            if state.windows[index].windowTitle?.isEmpty ?? true, !browserWindow.activeTitle.isEmpty {
                state.windows[index].title = browserWindow.activeTitle
            }
        }
        return pairs.count
    }

    // MARK: Actions

    func open(_ window: PreviewWindow) {
        guard let state else { return }
        let app = state.app
        hide()
        TaskbarModel.shared.show(windowID: window.id, of: app, on: window.spaceID, minimized: window.isMinimized)
    }

    func select(_ tab: PreviewTab, in window: PreviewWindow) {
        guard let state else { return }
        let app = state.app
        hide()
        switch tab.source {
        case .native(let element):
            WindowManager.press(element)
            TaskbarModel.shared.show(windowID: window.id, of: app, on: window.spaceID, minimized: window.isMinimized)
        case .browser(let windowID, let index):
            guard let bundleID = app.bundleIdentifier, let family = state.family else { return }
            let (id, spaceID, minimized) = (window.id, window.spaceID, window.isMinimized)
            DispatchQueue.global(qos: .userInitiated).async {
                _ = BrowserScripting.select(bundleID: bundleID, family: family, windowID: windowID, tab: index)
                DispatchQueue.main.async {
                    TaskbarModel.shared.show(windowID: id, of: app, on: spaceID, minimized: minimized)
                }
            }
        }
    }

    func close(_ tab: PreviewTab) {
        guard let state, let bundleID = state.app.bundleIdentifier, let family = state.family,
              case .browser(let windowID, let index) = tab.source else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            BrowserScripting.closeTab(bundleID: bundleID, family: family, windowID: windowID, tab: index)
            DispatchQueue.main.async { [weak self] in self?.reload(after: 0.15) }
        }
    }

    func close(_ window: PreviewWindow) {
        guard let state else { return }
        let app = state.app
        if let browserWindowID = window.browserWindowID, let bundleID = app.bundleIdentifier, let family = state.family {
            DispatchQueue.global(qos: .userInitiated).async {
                BrowserScripting.closeWindow(bundleID: bundleID, family: family, windowID: browserWindowID)
                DispatchQueue.main.async { [weak self] in self?.reload(after: 0.2) }
            }
        } else if WindowManager.close(windowID: window.id, of: app) {
            reload(after: 0.3)
        }
    }

    /// New Tab (or New Window) in the window on this button's desktop.
    func newItem() {
        guard let state, let title = state.newItemTitle else { return }
        let app = state.app
        let target = state.windows.first { !$0.isMinimized } ?? state.windows.first
        hide()
        if let family = state.family, let bundleID = app.bundleIdentifier {
            let browserWindowID = target?.browserWindowID
            let place = target.map { (id: $0.id, spaceID: $0.spaceID, minimized: $0.isMinimized) }
            DispatchQueue.global(qos: .userInitiated).async {
                BrowserScripting.newTab(bundleID: bundleID, family: family, windowID: browserWindowID)
                DispatchQueue.main.async {
                    if let place {
                        TaskbarModel.shared.show(windowID: place.id, of: app, on: place.spaceID, minimized: place.minimized)
                    } else {
                        WindowManager.activate(app)
                    }
                }
            }
            return
        }
        // Other apps: bring the window forward, then choose the app's own menu item.
        var delay = 0.25
        if let target {
            let current = Set(Spaces.all().filter(\.isCurrent).map(\.id))
            if let space = target.spaceID, !current.contains(space) { delay = 1.0 }
            TaskbarModel.shared.show(windowID: target.id, of: app, on: target.spaceID, minimized: target.isMinimized)
        } else {
            WindowManager.activate(app)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if let item = WindowManager.menuItem(titled: [title], of: app) { WindowManager.press(item.element) }
        }
    }

    func resolve(_ notice: PreviewState.Notice) {
        switch notice {
        case .needsAutomation(_, let bundleID):
            notAllowed.remove(bundleID)
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        case .needsAccessibility:
            WindowManager.requestAccess()
        }
        hide()
    }

    /// Reads the windows and tabs again, after closing one.
    private func reload(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, let old = self.state, self.panel != nil else { return }
            let state = PreviewState(item: old.item, app: old.app)
            self.load(state)
            guard !state.windows.isEmpty else { self.hide(); return }
            self.state = state
            self.panel?.contentView = {
                let host = FirstMouseHostingView(rootView: PreviewView(state: state, controller: self))
                host.sizingOptions = []
                return host
            }()
            self.resize()
        }
    }
}

// MARK: - Views

struct PreviewView: View {
    @ObservedObject var state: PreviewState
    let controller: PreviewController

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: state.item.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                Text(state.appName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let desktop = state.desktopTitle {
                    Text(desktop)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: PreviewLayout.header)

            Divider().opacity(0.6)

            ScrollView {
                list.padding(PreviewLayout.listPadding)
            }
            .frame(height: min(PreviewLayout.listHeight(state), PreviewLayout.maxListHeight))

            if let title = state.newItemTitle {
                Divider().opacity(0.6)
                PreviewRow(height: PreviewLayout.footer - 1, action: controller.newItem) {
                    LucideIcon(.plus, size: 13, weight: 2.25)
                        .frame(width: 16)
                    Text(title).font(.system(size: 12))
                }
                .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .background(MouseCatcher(onHoverView: { inside, _ in controller.pointerInPanel(inside) }))
    }

    @ViewBuilder
    private var list: some View {
        VStack(spacing: 0) {
            if state.windows.isEmpty {
                message("No open windows")
            }
            ForEach(Array(state.windows.enumerated()), id: \.element.id) { index, window in
                if index > 0 { Color.clear.frame(height: PreviewLayout.groupGap) }
                if PreviewLayout.showsHeader(window, in: state) {
                    PreviewRow(
                        height: PreviewLayout.windowRow,
                        tooltip: window.title,
                        action: { controller.open(window) },
                        onClose: window.canClose ? { controller.close(window) } : nil
                    ) {
                        LucideIcon(window.isMinimized ? .squareMinus : .appWindowMac, size: 14)
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(window.title)
                            .font(.system(size: 12, weight: window.tabs.isEmpty ? .regular : .semibold))
                            .foregroundStyle(window.tabs.isEmpty ? Color.primary : Color.secondary)
                            .lineLimit(1)
                    }
                }
                ForEach(window.tabs) { tab in
                    PreviewRow(
                        height: PreviewLayout.tabRow,
                        highlighted: tab.isActive,
                        tooltip: tab.title,
                        action: { controller.select(tab, in: window) },
                        onClose: { if case .browser = tab.source { controller.close(tab) } }
                    ) {
                        Group {
                            if let icon = tab.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 16, height: 16)
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            } else if case .browser = tab.source {
                                LucideIcon(.globe, size: 14)
                                    .foregroundStyle(.secondary)
                            } else {
                                Circle()
                                    .fill(tab.isActive ? Color.accentColor : Color.clear)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tab.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            if let detail = tab.detail {
                                Text(detail)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            if state.loadingTabs {
                message("Loading tabs…")
            }
            if let notice = state.notice {
                PreviewRow(height: PreviewLayout.noticeRow, action: { controller.resolve(notice) }) {
                    LucideIcon(.lock, size: 13)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(noticeTitle(notice))
                            .font(.system(size: 11.5))
                            .lineLimit(1)
                        Text(noticeAction(notice))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 32)
            .frame(height: PreviewLayout.messageRow)
    }

    private func noticeTitle(_ notice: PreviewState.Notice) -> String {
        switch notice {
        case .needsAutomation(let name, _): return "Allow Spacebar to show \(name)'s tabs"
        case .needsAccessibility: return "Allow Accessibility to show windows and tabs"
        }
    }

    private func noticeAction(_ notice: PreviewState.Notice) -> String {
        switch notice {
        case .needsAutomation: return "Open Privacy & Security › Automation"
        case .needsAccessibility: return "Allow…"
        }
    }
}

/// A clickable row. Uses MouseCatcher because the preview panel never becomes
/// the key window, and SwiftUI's own hover tracking needs one.
private struct PreviewRow<Content: View>: View {
    let height: CGFloat
    var highlighted = false
    var tooltip: String? = nil
    let action: () -> Void
    var onClose: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            content()
            Spacer(minLength: 4)
            Color.clear.frame(width: onClose == nil ? 0 : 18)
        }
        .padding(.horizontal, 6)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(highlighted ? Color.accentColor.opacity(hover ? 0.28 : 0.18) : Color.primary.opacity(hover ? 0.08 : 0))
        )
        .overlay(MouseCatcher(tooltip: tooltip, onClick: { _ in action() }, onHover: { hover = $0 }))
        .overlay(alignment: .trailing) {
            if hover, let onClose {
                LucideIcon(.x, size: 11, weight: 2.5)
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.primary.opacity(0.1)))
                    .overlay(MouseCatcher(tooltip: "Close", onClick: { _ in onClose() }))
                    .padding(.trailing, 6)
            }
        }
    }
}
