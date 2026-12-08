import AppKit
import SwiftUI
import Carbon.HIToolbox

/// Clicking an empty desktop's number opens a small search box. Type an app's
/// name; the closest match shows faintly after what you've typed. Return goes
/// to that desktop and opens the app there.
@MainActor
final class DesktopLauncher {
    static let shared = DesktopLauncher()

    private var panel: PopupPanel?
    private var monitor: Any?
    private var lastDismiss = Date.distantPast
    private(set) var isOpen = false

    func toggle(for space: SpaceInfo, from view: NSView) {
        if isOpen {
            close()
            return
        }
        // This press on the taskbar already closed it, or a click outside just did.
        if TaskbarPress.closedLauncher || Date().timeIntervalSince(lastDismiss) < 0.3 { return }
        open(for: space, from: view)
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        isOpen = false
        lastDismiss = Date()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        Popup.hide(panel)
    }

    private func open(for space: SpaceInfo, from view: NSView) {
        guard let window = view.window, let screen = window.screen else { return }
        StartMenuController.shared.close(reason: "desktop launcher")
        FlyoutController.shared.closeUnpinned()
        PreviewController.shared.hide()
        if AppCatalog.shared.apps.isEmpty { AppCatalog.shared.reload() }

        let state = StartMenuState()
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        let size = NSSize(width: 300, height: 46)
        let gap: CGFloat = 6
        let x = min(max(anchor.minX - 4, screen.frame.minX + gap), screen.frame.maxX - size.width - gap)
        let target = NSRect(x: x, y: screen.frame.minY + TaskbarMetrics.height(for: screen) + gap,
                            width: size.width, height: size.height)

        let panel = PopupPanel(frame: target)
        let host = FirstMouseHostingView(rootView: DesktopLauncherView(state: state, space: space))
        host.sizingOptions = []
        panel.contentView = host
        panel.onDismiss = { [weak self] _ in self?.close() }
        panel.keyHandler = { [weak self] event in
            switch Int(event.keyCode) {
            case kVK_Escape:
                if state.query.isEmpty { self?.close() } else { state.query = "" }
                return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                let results = state.results
                if results.indices.contains(state.selection) {
                    self?.launch(results[state.selection].url, on: space)
                }
                return true
            case kVK_Tab, kVK_RightArrow:
                // Accept the suggestion.
                if let match = state.results[safe: state.selection], match.name.lowercased().hasPrefix(state.query.lowercased()),
                   match.name.count > state.query.count {
                    state.query = match.name
                    return true
                }
                return event.keyCode == UInt16(kVK_Tab)
            case kVK_DownArrow:
                state.moveSelection(by: 1)
                return true
            case kVK_UpArrow:
                state.moveSelection(by: -1)
                return true
            default:
                return false
            }
        }
        self.panel = panel
        isOpen = true
        Popup.show(panel, at: target)
        monitor = Popup.outsideClickMonitor { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// Goes to the desktop, then opens the app there.
    func launch(_ url: URL, on target: SpaceInfo) {
        close()
        Task { @MainActor in
            if !target.isCurrent {
                let display = Spaces.all().filter { $0.displayUUID == target.displayUUID }
                if let here = display.firstIndex(where: \.isCurrent),
                   let there = display.firstIndex(where: { $0.id == target.id }),
                   Spaces.step(by: there - here) {
                    try? await Task.sleep(for: .seconds(0.45 + 0.3 * Double(abs(there - here))))
                } else {
                    // Switching desktops needs Accessibility; open it here meanwhile.
                    WindowManager.requestAccessOnce()
                }
            }
            Self.openHere(url)
        }
    }

    /// Opens an app on the current desktop. If it's already running with windows
    /// on other desktops, just activating it would jump there, so first ask it
    /// for a new window, which opens here.
    private static func openHere(_ url: URL) {
        let bundleID = Bundle(url: url)?.bundleIdentifier
        guard let bundleID,
              let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            TaskbarModel.shared.launch(url)
            return
        }
        if running.isHidden { running.unhide() }
        if let family = BrowserScripting.family(of: bundleID) {
            DispatchQueue.global(qos: .userInitiated).async {
                BrowserScripting.newTab(bundleID: bundleID, family: family, windowID: nil)   // a new window
                DispatchQueue.main.async { running.activate(options: []) }
            }
            return
        }
        if let item = WindowManager.menuItem(titled: ["New Window", "New Finder Window", "New Document"], of: running) {
            WindowManager.press(item.element)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { running.activate(options: []) }
            return
        }
        TaskbarModel.shared.launch(url)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - View

struct DesktopLauncherView: View {
    @ObservedObject var state: StartMenuState
    let space: SpaceInfo
    @FocusState private var focused: Bool

    private var match: AppEntry? { state.results[safe: state.selection] }

    /// The rest of the suggested name, shown faintly after what's typed. When the
    /// match doesn't start with the text (say "code" for Visual Studio Code),
    /// the whole name follows an arrow.
    private var suggestion: String {
        guard let match, !state.query.isEmpty else { return "" }
        if match.name.lowercased().hasPrefix(state.query.lowercased()) {
            return String(match.name.dropFirst(state.query.count))
        }
        return "  →  " + match.name
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let match {
                    Image(nsImage: IconCache.icon(for: match.url))
                        .resizable()
                        .interpolation(.high)
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 22, height: 22)

            ZStack(alignment: .leading) {
                // The typed text, invisible, so the suggestion lines up right after it.
                (Text(state.query).foregroundColor(.clear)
                    + Text(suggestion).foregroundColor(Color.primary.opacity(0.35)))
                    .font(.system(size: 14))
                    .lineLimit(1)
                    .allowsHitTesting(false)
                TextField(placeholder, text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($focused)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PopupBackground())
        .defaultFocus($focused, true)
        .onAppear {
            focused = true
            DispatchQueue.main.async { focused = true }
        }
    }

    private var placeholder: String {
        space.number.map { "Open an app on Desktop \($0)" } ?? "Open an app"
    }
}
