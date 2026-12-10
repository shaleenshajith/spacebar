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

/// Next to Start: opens the home folder. Right-click for Finder's favourites.
struct HomeButton: View {
    @ObservedObject var home = HomeFolder.shared

    var body: some View {
        BarIconButton(
            icon: .house,
            tooltip: { "Open \(home.name)" },
            onClick: { home.open() },
            menu: { home.menu() }
        )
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
    @State private var hover = false
    @State private var pressed = false

    var body: some View {
        LucideIcon(icon, size: 17)
            .foregroundStyle(Color.primary)
            .frame(width: 30, height: TaskbarMetrics.buttonHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.09 : 0))
            )
            .scaleEffect(pressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .overlay(
                MouseCatcher(
                    tooltip: tooltip(),
                    onClick: { _ in onClick() },
                    onHover: { hover = $0 },
                    onPress: { pressed = $0 },
                    menu: menu
                )
            )
    }
}
