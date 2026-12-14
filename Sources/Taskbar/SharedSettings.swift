import AppKit
import UniformTypeIdentifiers

/// The settings one Mac can pass to another: what's on the bar and how it
/// behaves. Not your to-dos, stopwatches, timers, clipboard or screen time.
///
/// Settings › General has Export… and Import…. For scripts (see scripts/deploy.sh):
///   Spacebar --export-settings FILE   writes this Mac's settings, then exits
///   Spacebar --import-settings FILE   applies a file's settings as it starts
@MainActor
enum SharedSettings {
    private static let dockKey = "keepWindowsAboveTaskbar"

    /// Everything a file carries. A setting the file leaves out goes back to its default.
    static let keys = [
        "pinnedApps", "showLabels", "centerIcons", "hiddenTrayWidgets", "trayWidgetOrder",
        "homeFolderPath", "homeKeyOpensStart", "hiddenStartApps",
        dockKey, "keepAwakeDisplay", "worldClockCities", "weatherPlace", "checksForUpdates", "showsCopyNote",
    ]

    private static let marker = "SpacebarSettings"

    enum Failure: LocalizedError {
        case notSettings

        var errorDescription: String? { "That file isn't Spacebar settings." }
    }

    // MARK: Files

    static func data() throws -> Data {
        var settings: [String: Any] = [:]
        for key in keys {
            if let value = UserDefaults.standard.object(forKey: key) { settings[key] = value }
        }
        let file: [String: Any] = [marker: 1, "settings": settings]
        return try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
    }

    static func export(to url: URL) throws {
        try data().write(to: url, options: .atomic)
    }

    /// The settings in a file, keeping only the ones Spacebar shares.
    static func read(_ data: Data) throws -> [String: Any] {
        guard let file = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              file[marker] != nil, let settings = file["settings"] as? [String: Any]
        else { throw Failure.notSettings }
        return settings.filter { keys.contains($0.key) }
    }

    /// Replaces this Mac's shared settings with these. Spacebar reads them as
    /// it starts, so restart it after (the command-line import runs first thing).
    static func apply(_ settings: [String: Any]) {
        let defaults = UserDefaults.standard
        for key in keys where key != dockKey {
            if let value = settings[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        // Tuck the Dock away or put it back now, not just the setting.
        let keepAbove = settings[dockKey] as? Bool ?? true
        if keepAbove != DockReserve.isEnabled { DockReserve.setEnabled(keepAbove) }
    }

    // MARK: Command line

    /// `--export-settings FILE` and `--import-settings FILE`. Returns false when
    /// Spacebar should stop instead of starting (after an export).
    static func handleCommandLine() -> Bool {
        let arguments = CommandLine.arguments
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        if let path = value(after: "--export-settings") {
            do {
                try export(to: URL(fileURLWithPath: path))
                print("Exported Spacebar's settings to \(path)")
            } catch {
                FileHandle.standardError.write(Data("Couldn't export Spacebar's settings: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
            return false
        }
        if let path = value(after: "--import-settings") {
            do {
                apply(try read(Data(contentsOf: URL(fileURLWithPath: path))))
                TaskbarLog.write("Imported settings from \(path)")
            } catch {
                TaskbarLog.write("Couldn't import settings from \(path): \(error.localizedDescription)")
            }
        }
        return true
    }

    // MARK: Settings window

    static func exportWithPanel() {
        NSApp.activate()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Spacebar Settings.plist"
        panel.allowedContentTypes = [.propertyList]
        panel.message = "Pinned apps, widgets, the Home folder and other settings, to import on another Mac. Not your to-dos, stopwatches or clipboard."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try export(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static func importWithPanel() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        panel.message = "Choose settings exported from Spacebar."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let settings: [String: Any]
        do {
            settings = try read(Data(contentsOf: url))
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Use the settings in “\(url.deletingPathExtension().lastPathComponent)”?"
        alert.informativeText = "Pinned apps, widgets, the Home folder, the Home key and the other shared settings are replaced, then Spacebar restarts. Your to-dos, stopwatches and clipboard stay as they are."
        alert.addButton(withTitle: "Import and Restart")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        apply(settings)
        TaskbarLog.write("Imported settings from \(url.path)")
        relaunchSpacebar()
    }
}
