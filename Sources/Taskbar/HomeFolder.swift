import AppKit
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

    /// Opens the folder in a new Finder window on the desktop you're on. Opening
    /// it the usual way would jump to a Finder window already showing it,
    /// even one on another desktop.
    func open() {
        // A folder that was moved or deleted falls back to Downloads.
        if !FileManager.default.fileExists(atPath: url.path) { reset() }
        let folder = url
        DispatchQueue.global(qos: .userInitiated).async {
            let opened = Self.newFinderWindow(at: folder.path)
            if !opened {
                DispatchQueue.main.async { NSWorkspace.shared.open(folder) }
            }
        }
    }

    /// Asks Finder for a new window, which always opens on the current desktop.
    /// macOS asks once whether Spacebar may control Finder.
    nonisolated private static func newFinderWindow(at path: String) -> Bool {
        let script = """
            on run argv
              tell application "Finder"
                make new Finder window to (POSIX file (item 1 of argv) as alias)
                activate
              end tell
            end run
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, path]
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do { try process.run() } catch { return false }
        let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            TaskbarLog.write("Home: couldn't ask Finder for a new window: \(errorText.prefix(160))")
        }
        return process.terminationStatus == 0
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

    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addAction("Open \(name)", symbol: "folder") { self.open() }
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

/// Next to Start: opens the home folder. Right-click to choose a different one.
struct HomeButton: View {
    @ObservedObject var home = HomeFolder.shared
    @State private var hover = false
    @State private var pressed = false

    var body: some View {
        LucideIcon(.house, size: 17)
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
                    tooltip: "Open \(home.name)",
                    onClick: { _ in home.open() },
                    onHover: { hover = $0 },
                    onPress: { pressed = $0 },
                    menu: { home.menu() }
                )
            )
    }
}
