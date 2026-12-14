import AppKit
import SwiftUI

/// The Trash, for the button next to Home: opens it, and empties it after asking.
enum Trash {
    static var folder: URL {
        FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
    }

    /// How many items are in your Trash, or nil if Spacebar can't tell. Listing
    /// the Trash needs Full Disk Access, but its folder's link count doesn't: on
    /// APFS that's two, plus one for each item inside, Finder's hidden .DS_Store too.
    static func itemCount() -> Int? {
        let path = folder.path
        var volume = statfs()
        guard statfs(path, &volume) == 0 else { return nil }
        let type = withUnsafeBytes(of: volume.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard type == "apfs" else { return nil }   // elsewhere it counts folders only
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let hasDSStore = FileManager.default.fileExists(atPath: folder.appendingPathComponent(".DS_Store").path)
        return count(linkCount: Int(info.st_nlink), hasDSStore: hasDSStore)
    }

    static func count(linkCount: Int, hasDSStore: Bool) -> Int {
        max(0, linkCount - 2 - (hasDSStore ? 1 : 0))
    }

    /// "Open Trash (3 items)", or without the count if it isn't known.
    static func tooltip(count: Int?) -> String {
        switch count {
        case 0: return "Open Trash (empty)"
        case 1: return "Open Trash (1 item)"
        case let count?: return "Open Trash (\(count.formatted()) items)"
        case nil: return "Open Trash"
        }
    }

    /// In a new Finder window on the desktop you're on, like Home.
    @MainActor
    static func open() {
        let script = """
            tell application "Finder"
              make new Finder window to trash
              activate
            end tell
            """
        let folder = folder
        DispatchQueue.global(qos: .userInitiated).async {
            if case .failure(let failure) = FinderScript.run(script) {
                TaskbarLog.write("Couldn't ask Finder to open the Trash: \(failure)")
                DispatchQueue.main.async { NSWorkspace.shared.open(folder) }
            }
        }
    }

    /// Files dropped on the Trash button. Finder moves them, so Put Back works
    /// and it makes its sound; a disk dropped there is ejected, as in the Dock.
    @MainActor
    static func take(_ urls: [URL]) -> Bool {
        let isDisk: (URL) -> Bool = { (try? $0.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true }
        for disk in urls where isDisk(disk) {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: disk)
            } catch {
                TaskbarLog.write("Couldn't eject \(disk.path): \(error.localizedDescription)")
                NSSound.beep()
            }
        }
        let files = urls.filter { !isDisk($0) && $0.standardizedFileURL != folder.standardizedFileURL }
        guard !files.isEmpty else { return true }
        let script = """
            on run argv
              set targets to {}
              repeat with p in argv
                set end of targets to ((POSIX file (contents of p)) as alias)
              end repeat
              tell application "Finder" to delete targets
            end run
            """
        DispatchQueue.global(qos: .userInitiated).async {
            guard case .failure(let failure) = FinderScript.run(script, files.map(\.path)) else { return }
            TaskbarLog.write("Finder couldn't move \(files.count) item(s) to the Trash (\(failure)); asking macOS instead")
            DispatchQueue.main.async {
                NSWorkspace.shared.recycle(files) { _, error in
                    if let error { TaskbarLog.write("Couldn't move to the Trash: \(error.localizedDescription)") }
                }
            }
        }
        return true
    }

    @MainActor
    static func menu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addAction("Open Trash", symbol: "trash") { open() }
        menu.addItem(.separator())
        let empty = menu.addAction("Empty Trash…") { confirmEmpty() }
        empty.isEnabled = itemCount() != 0
        return menu
    }

    /// Asks first, as Finder does: emptying the Trash can't be undone.
    @MainActor
    static func confirmEmpty() {
        let count = itemCount()
        guard count != 0 else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Are you sure you want to permanently erase the items in the Trash?"
        switch count {
        case 1: alert.informativeText = "1 item will be deleted immediately. You can't undo this action."
        case let count?: alert.informativeText = "\(count.formatted()) items will be deleted immediately. You can't undo this action."
        case nil: alert.informativeText = "You can't undo this action."
        }
        alert.alertStyle = .warning
        alert.icon = NSImage(named: NSImage.trashFullName)
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        empty()
    }

    /// Finder empties it, so files in use and locked files are handled as usual.
    /// Spacebar has already asked, so Finder's own warning is switched off just
    /// for this, then put back as it was.
    @MainActor
    private static func empty() {
        let script = """
            with timeout of 3600 seconds
              tell application "Finder"
                set warned to warns before emptying of trash
                set warns before emptying of trash to false
                try
                  empty trash
                on error message number code
                  set warns before emptying of trash to warned
                  error message number code
                end try
                set warns before emptying of trash to warned
              end tell
            end timeout
            """
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FinderScript.run(script)
            DispatchQueue.main.async {
                switch result {
                case .success:
                    TaskbarLog.write("Emptied the Trash")
                case .failure(.notAllowed):
                    askForAutomation()
                case .failure(.failed(let reason)):
                    TaskbarLog.write("Couldn't empty the Trash: \(reason)")
                    showFailure(reason)
                }
            }
        }
    }

    /// macOS said no: explain, and open the Automation list.
    @MainActor
    private static func askForAutomation() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Allow Spacebar to empty the Trash?"
        alert.informativeText = "Spacebar empties the Trash through Finder. Turn on Finder under Spacebar in Privacy & Security › Automation, then try again."
        alert.addButton(withTitle: "Open Automation Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            Permissions.open("Privacy_Automation")
        }
    }

    @MainActor
    private static func showFailure(_ reason: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "The Trash couldn't be emptied."
        alert.informativeText = reason.isEmpty ? "Finder didn't say why. Try emptying it from Finder." : "Finder said: \(reason)"
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

/// Next to Home: opens the Trash. Right-click to empty it.
struct TrashButton: View {
    var body: some View {
        BarIconButton(
            icon: .trash2,
            tooltip: { Trash.tooltip(count: Trash.itemCount()) },
            onClick: { Trash.open() },
            menu: { Trash.menu() },
            onDropFiles: { Trash.take($0) }
        )
    }
}
