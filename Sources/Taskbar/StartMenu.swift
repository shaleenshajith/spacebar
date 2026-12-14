import AppKit
import SwiftUI
import Carbon.HIToolbox
import Collaboration
import UniformTypeIdentifiers

// MARK: - App catalog

struct AppEntry: Identifiable, Hashable {
    let url: URL
    let name: String
    var id: String { url.path }
}

@MainActor
final class AppCatalog: ObservableObject {
    static let shared = AppCatalog()
    private static let hiddenKey = "hiddenStartApps"

    /// What Start lists: every app found, less the ones you've hidden.
    @Published private(set) var apps: [AppEntry] = []
    /// Apps you've hidden from Start, by path. A pinned one still shows under Pinned.
    @Published private(set) var hiddenPaths: Set<String>
    private var found: [AppEntry] = []

    private init() {
        hiddenPaths = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? [])
    }

    func reload() {
        found = Self.scan()
        apps = found.filter { !hiddenPaths.contains($0.url.path) }
    }

    func hide(_ url: URL) {
        hiddenPaths.insert(url.path)
        saveHidden()
    }

    func unhideAll() {
        hiddenPaths = []
        saveHidden()
    }

    /// The hidden apps' names, A to Z, for Settings.
    var hiddenNames: [String] {
        hiddenPaths.map { appDisplayName(for: URL(fileURLWithPath: $0)) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func saveHidden() {
        UserDefaults.standard.set(hiddenPaths.sorted(), forKey: Self.hiddenKey)
        apps = found.filter { !hiddenPaths.contains($0.url.path) }
    }

    /// All apps, grouped under their first letter ("#" for digits and symbols).
    var sections: [(letter: String, entries: [AppEntry])] {
        var sections: [(letter: String, entries: [AppEntry])] = []
        for entry in apps {
            let first = entry.name.first.map { String($0).uppercased() } ?? "#"
            let letter = first.rangeOfCharacter(from: .letters) != nil ? first : "#"
            if sections.last?.letter == letter {
                sections[sections.count - 1].entries.append(entry)
            } else {
                sections.append((letter, [entry]))
            }
        }
        return sections
    }

    private static func scan() -> [AppEntry] {
        let fileManager = FileManager.default
        var seen = Set<String>()
        var found: [AppEntry] = []

        func add(_ url: URL) {
            if seen.insert(url.resolvingSymlinksInPath().path).inserted {
                found.append(AppEntry(url: url, name: appDisplayName(for: url)))
            }
        }

        // Three folders deep, for apps such as Creative Cloud, which is in
        // /Applications/Utilities/Adobe Creative Cloud/ACC.
        func visit(_ directory: URL, depth: Int) {
            guard let children = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            for url in children {
                if url.pathExtension == "app" {
                    // Installers put helpers that never show a window in subfolders.
                    if depth == 0 || !isBackgroundOnly(url) { add(url) }
                } else if depth < 3,
                          let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                          values.isDirectory == true, values.isPackage != true {
                    visit(url, depth: depth + 1)
                }
            }
        }

        for root in ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"] {
            visit(URL(fileURLWithPath: root), depth: 0)
        }
        add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))

        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func isBackgroundOnly(_ app: URL) -> Bool {
        AppKind.isBackgroundOnly(Bundle(url: app)?.infoDictionary)
    }
}

/// What an app's Info.plist says about how it shows itself.
enum AppKind {
    /// LSBackgroundOnly: never a window, menu bar icon or Dock icon.
    static func isBackgroundOnly(_ info: [String: Any]?) -> Bool {
        flag("LSBackgroundOnly", in: info)
    }

    /// LSUIElement or LSBackgroundOnly: made to live in the menu bar or the
    /// background, like Tailscale or Creative Cloud, not in the Dock.
    static func isMenuBarOrBackground(_ info: [String: Any]?) -> Bool {
        flag("LSUIElement", in: info) || flag("LSBackgroundOnly", in: info)
    }

    /// These keys are written as booleans, numbers or strings ("1", "YES").
    private static func flag(_ key: String, in info: [String: Any]?) -> Bool {
        switch info?[key] {
        case let value as Bool: return value
        case let value as NSNumber: return value.boolValue
        case let value as String: return ["1", "yes", "true"].contains(value.lowercased())
        default: return false
        }
    }
}

// MARK: - Search state

@MainActor
final class StartMenuState: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { selection = 0 } }
    }
    @Published var selection = 0
    /// Bumped to put the cursor back in the search field.
    @Published var focusRequest = 0

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var results: [AppEntry] {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }

        func rank(_ name: String) -> Int? {
            let lower = name.lowercased()
            if lower.hasPrefix(query) { return 0 }
            if lower.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 1 }
            if lower.contains(query) { return 2 }
            let initials = String(lower.split(separator: " ").compactMap(\.first))
            if initials.hasPrefix(query) { return 3 }
            return nil
        }

        var ranked: [(entry: AppEntry, rank: Int)] = []
        for entry in AppCatalog.shared.apps {
            if let rank = rank(entry.name) { ranked.append((entry, rank)) }
        }
        ranked.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.entry.name.localizedStandardCompare(b.entry.name) == .orderedAscending
        }
        return ranked.map(\.entry)
    }

    func moveSelection(by offset: Int) {
        let count = results.count
        guard count > 0 else { return }
        selection = min(max(selection + offset, 0), count - 1)
    }

    func openSelection() -> Bool {
        let results = results
        guard results.indices.contains(selection) else { return false }
        TaskbarModel.shared.launch(results[selection].url)
        return true
    }
}

// MARK: - Window

@MainActor
final class StartMenuController {
    static let shared = StartMenuController()

    private var panel: PopupPanel?
    private var clickMonitor: Any?
    private var lastDismiss = Date.distantPast

    var isOpen: Bool { panel != nil }

    /// Opened by resting the pointer on the Start button, without the keyboard,
    /// so it closes when the pointer leaves. Clicking the button, pressing Home
    /// or ⌃⎋, or clicking into the menu keeps it, ready for typing.
    private(set) var isPeeking = false
    /// The pointer is on the Start button (see TaskbarPanel.sendEvent).
    private(set) var isButtonHovered = false
    private var buttonFrame: NSRect?
    private var hoverScreen: NSScreen?
    private var hoverDelay: Timer?
    private var peekWatch: Timer?
    private var pointerLeft: Date?

    func toggle(on screen: NSScreen?, source: String = "toggle") {
        TaskbarLog.write("Start menu toggle from \(source), open: \(isOpen)")
        if isOpen, isPeeking, let panel {
            stopPeeking()
            panel.makeKey()
            return
        }
        if isOpen {
            close(reason: "toggled")
            return
        }
        // This press on the taskbar already closed it.
        if TaskbarPress.closedStartMenu { return }
        // Ignore the click that just closed the menu by leaving it.
        guard Date().timeIntervalSince(lastDismiss) > 0.3 else { return }
        guard let screen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        open(on: screen)
    }

    // MARK: Hover

    func hoverButton(inside: Bool, view: NSView) {
        hoverDelay?.invalidate()
        hoverDelay = nil
        isButtonHovered = inside
        guard inside else { return }
        if let window = view.window {
            buttonFrame = window.convertToScreen(view.convert(view.bounds, to: nil))
        }
        hoverScreen = view.window?.screen
        guard !isOpen else { return }
        let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
            MainActor.assumeIsolated { StartMenuController.shared.peek() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverDelay = timer
    }

    private func peek() {
        hoverDelay = nil
        // Not over a flyout or the launcher you opened on purpose.
        guard isButtonHovered, !isOpen, NSEvent.pressedMouseButtons == 0, !DesktopLauncher.shared.isOpen,
              !FlyoutController.shared.hasUnpinnedOpenedOnPurpose,
              let screen = hoverScreen ?? NSScreen.main else { return }
        TaskbarLog.write("Start menu peeking")
        open(on: screen, takesFocus: false)
        isPeeking = true
        pointerLeft = nil
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { StartMenuController.shared.watchPeek() }
        }
        RunLoop.main.add(timer, forMode: .common)
        peekWatch = timer
    }

    /// Closes the menu once the pointer has been off it and the button for a
    /// moment, long enough to cross the gap between them.
    private func watchPeek() {
        guard isPeeking, let panel, !panel.isKeyWindow else {
            // Closed, or clicked into, so it now closes as when opened with a click.
            stopPeeking()
            return
        }
        let pointer = NSEvent.mouseLocation
        let busy = NSEvent.pressedMouseButtons != 0 || RunLoop.current.currentMode == .eventTracking
        let over = panel.frame.insetBy(dx: -4, dy: -4).contains(pointer)
            || (buttonFrame?.insetBy(dx: -2, dy: -2).contains(pointer) ?? false)
        if over || busy {
            pointerLeft = nil
            return
        }
        let left = pointerLeft ?? Date()
        pointerLeft = left
        if Date().timeIntervalSince(left) > 0.35 { close(reason: "pointer left") }
    }

    private func stopPeeking() {
        isPeeking = false
        pointerLeft = nil
        peekWatch?.invalidate()
        peekWatch = nil
    }

    // MARK: Opening and closing

    func open(on screen: NSScreen, takesFocus: Bool = true) {
        FlyoutController.shared.closeUnpinned()
        PreviewController.shared.hide()
        DesktopLauncher.shared.close()
        AppCatalog.shared.reload()

        let state = StartMenuState()
        let gap: CGFloat = 6
        let taskbarHeight = TaskbarMetrics.height(for: screen)
        let width: CGFloat = 340
        let height = min(620, screen.frame.height - taskbarHeight - 40)
        let x = TaskbarModel.shared.centered
            ? screen.frame.midX - width / 2
            : screen.frame.minX + gap
        let target = NSRect(x: x, y: screen.frame.minY + taskbarHeight + gap, width: width, height: height)

        let panel = PopupPanel(frame: target)
        let host = FirstMouseHostingView(rootView: StartMenuView(state: state, dismiss: { [weak self] in self?.close(reason: "opened an item") }))
        host.sizingOptions = []
        panel.contentView = host
        panel.onDismiss = { [weak self] reason in self?.close(reason: reason) }
        panel.keyHandler = { [weak self, weak panel] event in
            self?.handleKey(event, state: state, panel: panel) ?? false
        }
        self.panel = panel
        Popup.show(panel, at: target, takesFocus: takesFocus)

        clickMonitor = Popup.outsideClickMonitor { [weak self] in
            MainActor.assumeIsolated { self?.close(reason: "clicked outside") }
        }
    }

    func close(reason: String = "closed") {
        guard let panel else { return }
        TaskbarLog.write("Start menu closed: \(reason)")
        self.panel = nil
        stopPeeking()
        lastDismiss = Date()
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
        Popup.hide(panel)
    }

    private func handleKey(_ event: NSEvent, state: StartMenuState, panel: NSPanel?) -> Bool {
        // If the search field ever loses the cursor, typing still searches.
        let typingInField = panel?.firstResponder is NSTextView
        let printable = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).union(.whitespaces)
        if !typingInField,
           event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           let characters = event.characters, !characters.isEmpty,
           characters.unicodeScalars.allSatisfy({ printable.contains($0) }) {
            state.query += characters
            state.focusRequest += 1
            return true
        }

        switch Int(event.keyCode) {
        case kVK_Escape:
            if state.query.isEmpty { close(reason: "escape key") } else { state.query = "" }
            return true
        case kVK_DownArrow where state.isSearching:
            state.moveSelection(by: 1)
            return true
        case kVK_UpArrow where state.isSearching:
            state.moveSelection(by: -1)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if state.openSelection() { close(reason: "opened a search result") }
            return true
        default:
            return false
        }
    }
}

// MARK: - Views

struct StartMenuView: View {
    @ObservedObject var state: StartMenuState
    @ObservedObject var catalog = AppCatalog.shared
    @ObservedObject var model = TaskbarModel.shared
    let dismiss: () -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(12)

            Divider().opacity(0.6)

            if state.isSearching {
                searchResults
            } else {
                appList
            }

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
        .defaultFocus($searchFocused, true)
        .onAppear {
            searchFocused = true
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: state.focusRequest) { _, _ in
            searchFocused = true
        }
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("Search apps", text: $state.query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(searchFocused ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.1), lineWidth: 1)
        )
    }

    private var pinnedEntries: [AppEntry] {
        model.pins
            .map { URL(fileURLWithPath: $0.path) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { AppEntry(url: $0, name: appDisplayName(for: $0)) }
    }

    private var appList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !pinnedEntries.isEmpty {
                    SectionTitle(text: "Pinned")
                    let pinned = pinnedEntries
                    ForEach(Array(pinned.enumerated()), id: \.element.id) { index, entry in
                        AppRow(
                            entry: entry,
                            pinPosition: (isFirst: index == 0, isLast: index == pinned.count - 1),
                            dismiss: dismiss
                        )
                        // Drag a pinned app up or down to reorder it.
                        .onDrag { PinDrag.begin(entry.url) }
                        .onDrop(of: [.utf8PlainText], delegate: PinDropDelegate(target: entry.url))
                    }
                    Divider()
                        .opacity(0.6)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                }
                SectionTitle(text: "All apps")
                ForEach(catalog.sections, id: \.letter) { section in
                    LetterHeading(letter: section.letter)
                    ForEach(section.entries) { entry in
                        AppRow(entry: entry, dismiss: dismiss)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
    }

    private var searchResults: some View {
        let results = state.results
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if results.isEmpty {
                        Text("No apps match “\(state.query)”")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 30)
                    } else {
                        SectionTitle(text: "Apps")
                    }
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                        AppRow(
                            entry: entry,
                            subtitle: entry.url.deletingLastPathComponent().path,
                            selected: index == state.selection,
                            dismiss: dismiss
                        )
                        .id(entry.id)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
            .onChange(of: state.selection) { _, newValue in
                if results.indices.contains(newValue) {
                    proxy.scrollTo(results[newValue].id)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            UserAvatar()
            Text(NSFullUserName())
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 4)
            FooterButton(symbol: "doc", tooltip: "Documents") { _ in
                openFolder(.documentDirectory)
            }
            FooterButton(symbol: "arrow.down.circle", tooltip: "Downloads") { _ in
                openFolder(.downloadsDirectory)
            }
            FooterButton(symbol: "gearshape", tooltip: "System Settings") { _ in
                model.launch(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
                dismiss()
            }
            FooterButton(symbol: "power", tooltip: "Power") { view in
                Power.menu().popUpAbove(view)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(Color.primary.opacity(0.045))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func openFolder(_ directory: FileManager.SearchPathDirectory) {
        if let url = FileManager.default.urls(for: directory, in: .userDomainMask).first {
            NSWorkspace.shared.open(url)
        }
        dismiss()
    }
}

private struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 4)
    }
}

private struct LetterHeading: View {
    let letter: String

    var body: some View {
        Text(letter)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }
}

/// One app in the Start menu. Plain SwiftUI so the list scrolls normally.
private struct AppRow: View {
    let entry: AppEntry
    /// Set for rows in the Pinned section, which can be moved.
    var pinPosition: (isFirst: Bool, isLast: Bool)? = nil
    var subtitle: String? = nil
    var selected = false
    let dismiss: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(nsImage: IconCache.icon(for: entry.url))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.name)
                        .font(.system(size: 13))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "return")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, subtitle == nil ? 4 : 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(hover ? 0.08 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Open", action: open)
            if let pinPosition {
                Divider()
                Button("Move Up") { TaskbarModel.shared.movePin(entry.url, by: -1) }
                    .disabled(pinPosition.isFirst)
                Button("Move Down") { TaskbarModel.shared.movePin(entry.url, by: 1) }
                    .disabled(pinPosition.isLast)
                Divider()
            }
            if TaskbarModel.shared.isPinned(entry.url) {
                Button("Unpin from Taskbar") { TaskbarModel.shared.unpin(entry.url) }
            } else {
                Button("Pin to Taskbar") { TaskbarModel.shared.pin(entry.url) }
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                dismiss()
            }
            if pinPosition == nil {
                Divider()
                // For helpers such as uninstallers that installers leave in Applications.
                Button("Hide from Start") { AppCatalog.shared.hide(entry.url) }
            }
        }
    }

    private func open() {
        TaskbarModel.shared.launch(entry.url)
        dismiss()
    }
}

// MARK: - Reordering pinned apps

/// Drag and drop between Pinned rows. The drag carries data only Spacebar can
/// read, so dropping it on Finder or another app does nothing.
@MainActor
enum PinDrag {
    static var dragging: URL?

    static func begin(_ url: URL) -> NSItemProvider {
        dragging = url
        let provider = NSItemProvider()
        let path = url.path
        provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .ownProcess) { completion in
            completion(Data(path.utf8), nil)
            return nil
        }
        return provider
    }
}

private struct PinDropDelegate: DropDelegate {
    let target: URL

    func validateDrop(info: DropInfo) -> Bool { PinDrag.dragging != nil }

    /// Rows move out of the way as the dragged app passes over them.
    func dropEntered(info: DropInfo) {
        guard let dragging = PinDrag.dragging, dragging != target else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            TaskbarModel.shared.movePin(dragging, before: target)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        PinDrag.dragging = nil
        return true
    }
}

private struct UserAvatar: View {
    var body: some View {
        if let image = Self.picture {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 26, height: 26)
                .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
        }
    }

    private static let picture: NSImage? = {
        let identity = CBIdentity(name: NSUserName(), authority: CBIdentityAuthority.default())
        return (identity as? CBUserIdentity)?.image
    }()
}

private struct FooterButton: View {
    let symbol: String
    let tooltip: String
    let action: (NSView) -> Void
    @State private var hover = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13))
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.1 : 0))
            )
            .overlay(
                MouseCatcher(tooltip: tooltip, onClick: action, onHover: { hover = $0 })
            )
    }
}
