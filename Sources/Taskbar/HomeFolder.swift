import AppKit
import CoreServices
import SwiftUI

/// The folder the Home button opens: Downloads unless you choose another one.
@MainActor
final class HomeFolder: ObservableObject {
    static let shared = HomeFolder()
    private static let key = "homeFolderPath"

    @Published private(set) var url: URL

    private init() {
        url = Self.saved() ?? Self.downloads
    }

    static var downloads: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    var isDownloads: Bool { url.standardizedFileURL == Self.downloads.standardizedFileURL }

    /// The folder's name as Finder shows it.
    var name: String { FileManager.default.displayName(atPath: url.path) }

    /// Opens the folder in a new Finder window on the desktop you're on.
    func open() {
        // A folder that was moved or deleted falls back to Downloads.
        if !FileManager.default.fileExists(atPath: url.path) { reset() }
        FinderScript.openFolder(url)
    }

    func choose() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = url
        panel.prompt = "Choose"
        panel.message = "Choose the folder the Home button opens."
        if panel.runModal() == .OK, let chosen = panel.url {
            url = chosen
            UserDefaults.standard.set(chosen.path, forKey: Self.key)
        }
    }

    func reset() {
        url = Self.downloads
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    /// Right-click: the folders pinned in Finder's sidebar, then the choice of
    /// home folder. Without any favourites, it offers to open the home folder.
    func menu(favourites: [FinderFavourite] = FinderFavourite.all()) -> NSMenu {
        let menu = NSMenu()
        if favourites.isEmpty {
            menu.addAction("Open \(name)", symbol: "folder") { self.open() }
        } else {
            menu.addItem(.sectionHeader(title: "Finder Favourites"))
            for favourite in favourites {
                let item = menu.addAction(favourite.name) { favourite.open() }
                item.image = favourite.icon
                item.toolTip = (favourite.url.path as NSString).abbreviatingWithTildeInPath
            }
        }
        menu.addItem(.separator())
        menu.addAction("Choose Home Folder…", symbol: "folder.badge.gearshape") { self.choose() }
        menu.addAction("Use Downloads", checked: isDownloads) { self.reset() }
        return menu
    }

    private static func saved() -> URL? {
        guard let path = UserDefaults.standard.string(forKey: key),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
}

// MARK: - Finder's sidebar

/// A folder (or anything else) pinned under Favourites in Finder's sidebar.
struct FinderFavourite: Equatable {
    let name: String
    let url: URL

    /// What's in the sidebar now, in its order. Items that aren't files or
    /// folders (AirDrop, say), and ones on disks that aren't connected, are left out.
    static func all() -> [FinderFavourite] {
        (SidebarList.self as SidebarReading.Type).favourites()
    }

    /// Folders open in a new Finder window on the desktop you're on, like Home.
    /// Anything else (an app, a document) opens the usual way.
    @MainActor
    func open() {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
           !NSWorkspace.shared.isFilePackage(atPath: url.path) {
            FinderScript.openFolder(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Its icon as Finder shows it, menu sized.
    @MainActor
    var icon: NSImage? {
        guard let image = IconCache.icon(for: url).copy() as? NSImage else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

/// Reached through a protocol so the deprecated calls below don't warn on every
/// build: Swift only warns about a deprecated call outside deprecated code.
private protocol SidebarReading {
    static func favourites() -> [FinderFavourite]
}

/// Finder keeps its sidebar in a shared file list. Apple deprecated the API for it
/// in macOS 10.11 but it still works (checked on macOS 26), and unlike the file
/// behind it, it doesn't need Full Disk Access.
private enum SidebarList: SidebarReading {
    @available(macOS, deprecated: 10.11)
    static func favourites() -> [FinderFavourite] {
        guard let list = LSSharedFileListCreate(nil, kLSSharedFileListFavoriteItems.takeUnretainedValue(), nil)?
                .takeRetainedValue() else { return [] }
        var seed: UInt32 = 0
        guard let items = LSSharedFileListCopySnapshot(list, &seed)?.takeRetainedValue() as? [LSSharedFileListItem]
        else { return [] }
        // Never mount a disk or ask anything just to fill a menu.
        let flags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
        return items.compactMap { item in
            guard let url = LSSharedFileListItemCopyResolvedURL(item, flags, nil)?.takeRetainedValue() as URL?,
                  url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
            var name = LSSharedFileListItemCopyDisplayName(item).takeRetainedValue() as String
            if name.isEmpty { name = FileManager.default.displayName(atPath: url.path) }
            return FinderFavourite(name: name, url: url)
        }
    }
}

// MARK: - Finder scripting

/// Asks Finder to do things through AppleScript. macOS asks once whether
/// Spacebar may control Finder.
enum FinderScript {
    enum Failure: Error {
        case notAllowed
        case failed(String)
    }

    /// Opens a folder in a new Finder window, which always opens on the desktop
    /// you're on. Opening it the usual way would jump to a Finder window already
    /// showing it, even one on another desktop.
    static func openFolder(_ url: URL) {
        let script = """
            on run argv
              tell application "Finder"
                make new Finder window to (POSIX file (item 1 of argv) as alias)
                activate
              end tell
            end run
            """
        DispatchQueue.global(qos: .userInitiated).async {
            if case .failure(let failure) = run(script, [url.path]) {
                TaskbarLog.write("Couldn't ask Finder for a new window: \(failure)")
                DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            }
        }
    }

    /// Runs osascript. Call off the main thread: the first time, it waits for
    /// the user to answer macOS's permission prompt.
    static func run(_ script: String, _ arguments: [String] = []) -> Result<String, Failure> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script] + arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { return .failure(.failed(error.localizedDescription)) }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            if errorText.contains("-1743") || errorText.localizedCaseInsensitiveContains("not authorized") {
                return .failure(.notAllowed)
            }
            return .failure(.failed(String(errorText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))))
        }
        return .success(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

// MARK: - Buttons

/// Next to Start: opens the home folder. Rest the pointer on it, or
/// right-click, for Finder's favourites.
struct HomeButton: View {
    @ObservedObject var home = HomeFolder.shared

    var body: some View {
        BarIconButton(
            icon: .house,
            tooltip: { "Open \(home.name)" },
            onClick: {
                FlyoutController.shared.close(.home)
                home.open()
            },
            menu: { home.menu() },
            onHoverView: { inside, view in FlyoutController.shared.hoverButton(.home, inside: inside, view: view) }
        )
    }
}

/// What resting the pointer on Home shows: its right-click menu, as a flyout,
/// so it closes when the pointer moves away and a click on Home still opens
/// the home folder.
struct HomeFlyoutView: View {
    let favourites: [FinderFavourite]
    let close: () -> Void
    @ObservedObject var home = HomeFolder.shared

    static let width: CGFloat = 230
    static let rowHeight: CGFloat = 24
    /// More favourites than this scroll.
    static let maxRows = 14

    static func height(favourites: Int) -> CGFloat {
        let list = favourites == 0 ? rowHeight : 22 + CGFloat(min(favourites, maxRows)) * rowHeight
        return 6 + list + 9 + 2 * rowHeight + 6
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if favourites.isEmpty {
                HomeMenuRow(title: "Open \(home.name)", symbol: "folder") {
                    close()
                    home.open()
                }
            } else {
                Text("Finder Favourites")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .frame(height: 22, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(favourites, id: \.url) { favourite in
                            HomeMenuRow(title: favourite.name, image: favourite.icon,
                                        help: (favourite.url.path as NSString).abbreviatingWithTildeInPath) {
                                close()
                                favourite.open()
                            }
                        }
                    }
                }
                .scrollIndicators(favourites.count > Self.maxRows ? .automatic : .never)
                .frame(height: CGFloat(min(favourites.count, Self.maxRows)) * Self.rowHeight)
            }
            Divider()
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
            HomeMenuRow(title: "Choose Home Folder…", symbol: "folder.badge.gearshape") {
                close()
                home.choose()
            }
            HomeMenuRow(title: "Use Downloads", checked: home.isDownloads) {
                home.reset()
                close()
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PopupBackground())
    }
}

/// A row that looks and behaves like a menu item.
private struct HomeMenuRow: View {
    let title: String
    var image: NSImage? = nil
    var symbol: String? = nil
    var checked = false
    var help: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().interpolation(.high)
                    } else if let symbol {
                        Image(systemName: symbol).font(.system(size: 12))
                    } else if checked {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                    }
                }
                .frame(width: 16, height: 16)
                Text(title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(height: HomeFlyoutView.rowHeight)
            .foregroundStyle(hover ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(hover ? Color.accentColor : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help ?? "")
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// A plain icon in the bar, like Home and Trash: a hover fill, a press, and
/// a right-click menu.
struct BarIconButton: View {
    let icon: Lucide
    /// Asked again each time the pointer comes over it, so it can say what's current.
    let tooltip: () -> String
    let onClick: () -> Void
    let menu: () -> NSMenu
    /// Set to take files dropped on it.
    var onDropFiles: (([URL]) -> Bool)? = nil
    /// Set to open something when the pointer rests on it, which then stands
    /// in for the tooltip.
    var onHoverView: ((Bool, NSView) -> Void)? = nil
    @State private var hover = false
    @State private var dragOver = false
    @State private var pressed = false

    var body: some View {
        LucideIcon(icon, size: 17)
            .foregroundStyle(Color.primary)
            .frame(width: 30, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(dragOver ? Color.accentColor.opacity(0.3) : Color.primary.opacity(hover ? 0.09 : 0))
            )
            .scaleEffect(pressed ? 0.9 : dragOver ? 1.08 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .animation(.easeOut(duration: 0.12), value: dragOver)
            .overlay(
                MouseCatcher(
                    tooltip: onHoverView == nil ? tooltip() : nil,
                    label: tooltip(),
                    onClick: { _ in onClick() },
                    onHover: { hover = $0 },
                    onPress: { pressed = $0 },
                    menu: menu,
                    onHoverView: onHoverView,
                    onDropFiles: onDropFiles,
                    onDragOver: { dragOver = $0 }
                )
            )
    }
}
