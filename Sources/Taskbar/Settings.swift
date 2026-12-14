import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Windows

/// Spacebar's ordinary windows: Settings and Welcome.
@MainActor
final class SpacebarWindows {
    static let shared = SpacebarWindows()

    enum SettingsTab: String { case general, widgets, permissions, about }

    private var settings: NSWindow?
    private var welcome: NSWindow?
    private var update: NSWindow?
    private let settingsTab = SettingsTabState()

    func showSettings(_ tab: SettingsTab? = nil) {
        if let tab { settingsTab.tab = tab }
        let window = settings ?? makeWindow(title: "Spacebar Settings", size: NSSize(width: 540, height: 560),
                                           content: SettingsView(tab: settingsTab))
        settings = window
        present(window)
    }

    func showWelcome() {
        let window = welcome ?? makeWindow(title: "Welcome to Spacebar", size: NSSize(width: 500, height: 500),
                                          content: WelcomeView(close: { [weak self] in self?.welcome?.close() }))
        welcome = window
        present(window)
    }

    func showUpdate() {
        let height = UpdateView.height(for: Updater.shared.state)
        let window = update ?? makeWindow(
            title: "Spacebar Update", size: NSSize(width: 460, height: height),
            content: UpdateView(close: { [weak self] in self?.closeUpdate() },
                                resize: { [weak self] in self?.resizeUpdate(to: $0) })
        )
        update = window
        present(window)
    }

    /// Grows or shrinks the update window downwards, keeping its top in place.
    private func resizeUpdate(to height: CGFloat) {
        guard let window = update else { return }
        var frame = window.frame
        let change = height - window.contentRect(forFrameRect: frame).height
        frame.origin.y -= change
        frame.size.height += change
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    func closeUpdate() {
        update?.close()
    }

    /// On first launch, if Spacebar still needs a permission.
    func showWelcomeIfNeeded() {
        let key = "shownWelcome"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if !WindowManager.isTrusted || !Spaces.canReadTitles { showWelcome() }
    }

    /// macOS's own About window, with the version and the icons' credit.
    func showAbout() {
        let credits = NSMutableAttributedString(
            string: "A Windows-style taskbar for macOS.\n\nIcons by Lucide (lucide.dev), under the ISC license.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        )
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        credits.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: credits.length))
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    private func makeWindow<Content: View>(title: String, size: NSSize, content: Content) -> NSWindow {
        let window = SpacebarWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: content)
        window.setContentSize(size)
        window.center()
        return window
    }

    private func present(_ window: NSWindow) {
        StartMenuController.shared.close(reason: "window opened")
        FlyoutController.shared.closeUnpinned()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

@MainActor
final class SettingsTabState: ObservableObject {
    @Published var tab: SpacebarWindows.SettingsTab = .general
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var tab: SettingsTabState

    var body: some View {
        TabView(selection: $tab.tab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SpacebarWindows.SettingsTab.general)
            WidgetSettings()
                .tabItem { Label("Widgets", systemImage: "square.grid.2x2") }
                .tag(SpacebarWindows.SettingsTab.widgets)
            PermissionSettings()
                .tabItem { Label("Permissions", systemImage: "lock.shield") }
                .tag(SpacebarWindows.SettingsTab.permissions)
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SpacebarWindows.SettingsTab.about)
        }
        .padding(12)
        .frame(width: 540, height: 560)
    }
}

struct GeneralSettings: View {
    @ObservedObject var model = TaskbarModel.shared
    @ObservedObject var home = HomeFolder.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject var catalog = AppCatalog.shared
    @State private var reservesDock = DockReserve.isEnabled
    @State private var homeKey = StartHotKeys.shared.homeKeyEnabled
    @State private var opensAtLogin = TaskbarModel.shared.launchesAtLogin
    @ObservedObject var copyNote = CopyNote.shared

    var body: some View {
        Form {
            Section("Taskbar") {
                Toggle("Show app names", isOn: $model.showLabels)
                Toggle("Center the app icons", isOn: $model.centered)
                Toggle(isOn: $reservesDock) {
                    Text("Keep windows above the taskbar")
                    Text("Tucks a small Dock under the taskbar, so maximized windows stop at its edge. Your own Dock settings come back when you turn this off or quit.")
                }
                .onChange(of: reservesDock) { _, on in DockReserve.setEnabled(on) }
            }
            Section("Start and Home") {
                Toggle(isOn: $homeKey) {
                    Text("Home key opens Start")
                    Text("Control-Escape always does.")
                }
                .onChange(of: homeKey) { _, on in StartHotKeys.shared.setHomeKeyEnabled(on) }
                LabeledContent("Home button opens") {
                    HStack {
                        Text(home.name)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { HomeFolder.shared.choose() }
                    }
                }
                LabeledContent {
                    Button("Show All") { catalog.unhideAll() }
                        .disabled(catalog.hiddenPaths.isEmpty)
                } label: {
                    Text("Hidden from Start")
                    Text(catalog.hiddenPaths.isEmpty
                         ? "None. Right-click an app in Start to hide it."
                         : catalog.hiddenNames.joined(separator: ", "))
                }
            }
            Section("Copying") {
                Toggle(isOn: $copyNote.isOn) {
                    Text("Show what you copy")
                    Text("A small note in the bottom-right corner, for ten seconds or until you paste. Passwords never show.")
                }
            }
            Section("Startup") {
                Toggle("Open Spacebar when you log in", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        if on != model.launchesAtLogin { model.toggleLaunchAtLogin() }
                        opensAtLogin = model.launchesAtLogin
                    }
            }
            Section("Updates") {
                Toggle(isOn: $updater.checksAutomatically) {
                    Text("Check for updates automatically")
                    Text("Once a day, Spacebar asks GitHub whether there's a newer version. It sends only its version number.")
                }
                LabeledContent {
                    Button("Check Now") { Updater.shared.checkNow() }
                        .disabled(updater.isBusy)
                } label: {
                    Text("Version \(Updater.currentVersion)")
                    Text(lastChecked)
                }
            }
            Section {
                LabeledContent {
                    HStack {
                        Button("Export…") { SharedSettings.exportWithPanel() }
                        Button("Import…") { SharedSettings.importWithPanel() }
                    }
                } label: {
                    Text("Copy settings to another Mac")
                    Text("Pinned apps, widgets, the Home folder and the Home key. Not your to-dos, stopwatches or clipboard.")
                }
            }
            Section {
                LabeledContent {
                    Button("Uninstall…") { Uninstaller.confirm() }
                } label: {
                    Text("Uninstall Spacebar")
                    Text("Puts your Dock back, removes Spacebar's settings and data, and moves it to the Trash.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            reservesDock = DockReserve.isEnabled
            homeKey = StartHotKeys.shared.homeKeyEnabled
            opensAtLogin = model.launchesAtLogin
        }
    }

    private var lastChecked: String {
        guard let date = updater.lastChecked else { return "Not checked yet" }
        let when = Calendar.current.isDateInToday(date)
            ? "today at \(date.formatted(date: .omitted, time: .shortened))"
            : date.formatted(date: .abbreviated, time: .shortened)
        return "Last checked \(when)"
    }
}

private struct WidgetSettings: View {
    @ObservedObject var widgets = TrayWidgets.shared

    var body: some View {
        Form {
            Section {
                ForEach(widgets.order) { widget in
                    Toggle(isOn: widgets.binding(widget)) {
                        HStack(spacing: 10) {
                            Group {
                                if widget == .system {
                                    // The ring's colours, green to red.
                                    SystemRing(levels: [.good, .warning, .serious, .critical], size: 15, lineWidth: 3)
                                } else {
                                    LucideIcon(widget.icon, size: 16)
                                }
                            }
                            .frame(width: 22)
                            .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(widget.name)
                                Text(widget.summary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("In the tray")
            } footer: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Drag widgets along the tray to rearrange them. The clock and the Show Desktop strip are always there.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if widgets.hasCustomOrder {
                        Button("Reset Order") { widgets.resetOrder() }
                            .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Saved data") {
                LabeledContent("Clipboard history") {
                    Button("Clear") { ClipboardModel.shared.clear() }
                }
                LabeledContent("Screen time") {
                    Button("Clear") { ScreenTimeModel.shared.clearAll() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct PermissionSettings: View {
    var body: some View {
        Form {
            Section {
                PermissionList()
            }
            Section("Automation") {
                Text("Some widgets ask once to control another app: browsers for their tabs, Finder for the Home button, and System Events for the dark mode switch. You'll find those under Privacy & Security › Automation.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Automation Settings") { Permissions.open("Privacy_Automation") }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutSettings: View {
    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "Version \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Spacebar")
                .font(.system(size: 22, weight: .semibold))
            Text(version)
                .foregroundStyle(.secondary)
            Text("A Windows-style taskbar for macOS: apps grouped by desktop, tab previews, a Start menu and tray widgets.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Text("Icons by Lucide (lucide.dev), under the ISC license.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack {
                Button("Check for Updates…") { Updater.shared.checkNow() }
                Button("Show Welcome") { SpacebarWindows.shared.showWelcome() }
                Button("Show Log") {
                    NSWorkspace.shared.activateFileViewerSelecting([TaskbarLog.url])
                }
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Permissions

/// Accessibility and Screen Recording, each with whether it's on and a button
/// to turn it on. Checks again every second, so a tick appears as soon as
/// you allow it in System Settings.
struct PermissionList: View {
    @State private var accessibility = WindowManager.isTrusted
    @State private var screenRecording = Spaces.canReadTitles
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 14) {
            PermissionRow(
                title: "Accessibility",
                detail: "Lists, switches, minimizes and closes windows, and moves them between desktops. Also lets the media and clipboard widgets press keys for you.",
                isOn: accessibility,
                action: {
                    WindowManager.requestAccess()
                    Permissions.open("Privacy_Accessibility")
                }
            )
            PermissionRow(
                title: "Screen & System Audio Recording",
                detail: "Shows window and tab titles in the hover list. Spacebar reads titles only; it never records the screen.",
                isOn: screenRecording,
                action: {
                    if !CGRequestScreenCaptureAccess() { Permissions.open("Privacy_ScreenCapture") }
                }
            )
        }
        .onReceive(ticker) { _ in
            accessibility = WindowManager.isTrusted
            screenRecording = Spaces.canReadTitles
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            LucideIcon(isOn ? .circleCheck : .circle, size: 20)
                .foregroundStyle(isOn ? Color(nsColor: .systemGreen) : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isOn {
                Text("On")
                    .foregroundStyle(.secondary)
            } else {
                Button("Allow…", action: action)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

@MainActor
enum Permissions {
    static func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    let close: () -> Void
    @State private var opensAtLogin = TaskbarModel.shared.launchesAtLogin

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to Spacebar")
                        .font(.system(size: 20, weight: .semibold))
                    Text("Two permissions let it show your windows and tabs. Turn each on in System Settings, then come back here.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            GroupBox {
                PermissionList()
                    .padding(8)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Good to know")
                    .font(.system(size: 13, weight: .semibold))
                Text("• Right-click an empty part of the taskbar for its settings, or open Spacebar Settings from there.")
                Text("• Control-Escape (or the Home key) opens Start.")
                Text("• Widgets in the tray can be added or removed in Settings › Widgets.")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)

            Toggle("Open Spacebar when you log in", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, on in
                    if on != TaskbarModel.shared.launchesAtLogin { TaskbarModel.shared.toggleLaunchAtLogin() }
                }

            Spacer(minLength: 0)
            HStack {
                Button("Open Settings") {
                    close()
                    SpacebarWindows.shared.showSettings(.widgets)
                }
                Spacer()
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500, height: 500)
    }
}

// MARK: - Uninstalling

@MainActor
enum Uninstaller {
    static func confirm() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Uninstall Spacebar?"
        alert.informativeText = """
            Spacebar will put your Dock back as it was, stop opening at login, forget its permissions, \
            delete its settings, to-dos, clipboard history and screen time, then move itself to the Trash and quit.
            """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        uninstall()
    }

    private static func uninstall() {
        TaskbarLog.write("Uninstalling")
        DockReserve.restoreIfReserved()
        try? SMAppService.mainApp.unregister()
        let bundleID = Bundle.main.bundleIdentifier ?? "local.Taskbar"
        for service in ["Accessibility", "ScreenCapture", "AppleEvents"] {
            runProcess("/usr/bin/tccutil", ["reset", service, bundleID], wait: true)
        }
        try? FileManager.default.removeItem(at: AppSupport.folder)
        try? FileManager.default.removeItem(at: TaskbarLog.url)
        UserDefaults.standard.removePersistentDomain(forName: bundleID)
        CleanExit.mark()
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, error in
            if let error { NSLog("Spacebar: couldn't move to the Trash: \(error.localizedDescription)") }
            // Nothing more to save: leave without writing settings back.
            exit(0)
        }
    }
}
