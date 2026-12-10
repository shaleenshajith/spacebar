import AppKit
import ServiceManagement

/// macOS gives apps no way to reserve screen space, but it does keep windows out
/// of the Dock's strip: maximize, zoom and tiling all stop above it. So, while this
/// is on, the Dock sits at the bottom, small and always shown, hidden right under
/// the taskbar. Your own Dock settings are saved first and put back when this is
/// turned off or when you quit Spacebar. They stay reserved when you log out or
/// restart, ready for next time. If Spacebar ends any other way (a force quit or
/// a crash), a small watcher puts them back (see CleanExit).
@MainActor
enum DockReserve {
    private static let enabledKey = "keepWindowsAboveTaskbar"
    private static let savedKey = "savedDockSettings"

    /// A Dock with 16 pt icons reserves a 36 pt strip (icon size + 20), the taskbar's height.
    private static let reservedSettings: [String: Any] = [
        "orientation": "bottom",
        "autohide": false,
        "tilesize": 16,
        "magnification": false,
    ]

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func applyAtLaunch() {
        if isEnabled { reserve() }
    }

    static func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        if enabled { reserve() } else { restore() }
    }

    /// Puts your Dock back as it was. Used when quitting Spacebar.
    static func restoreIfReserved() {
        if isEnabled { restore() }
    }

    /// `Spacebar --restore-dock`, run by the watcher after Spacebar ended
    /// without quitting. Leaves the Dock alone if Spacebar is running again.
    static func restoreAfterUnexpectedExit() {
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.Taskbar")
            .filter { $0.processIdentifier != me && !$0.isTerminated }
        guard others.isEmpty else { return }
        guard UserDefaults.standard.dictionary(forKey: savedKey) != nil else { return }
        TaskbarLog.write("Spacebar ended without quitting: putting the Dock back")
        restore()
    }

    private static func reserve() {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let alreadyReserved = dock?.string(forKey: "orientation") == "bottom"
            && dock?.bool(forKey: "autohide") == false
            && dock?.integer(forKey: "tilesize") == 16
            && dock?.bool(forKey: "magnification") == false
        guard !alreadyReserved else { return }

        // Save the user's own settings once, so they can be put back.
        if UserDefaults.standard.dictionary(forKey: savedKey) == nil {
            var saved: [String: Any] = [:]
            for key in reservedSettings.keys {
                if let value = dock?.object(forKey: key) { saved[key] = value }
            }
            UserDefaults.standard.set(saved, forKey: savedKey)
        }
        write(reservedSettings, deleteMissing: false)
    }

    private static func restore() {
        guard let saved = UserDefaults.standard.dictionary(forKey: savedKey) else { return }
        write(saved, deleteMissing: true)
        UserDefaults.standard.removeObject(forKey: savedKey)
    }

    private static func write(_ values: [String: Any], deleteMissing: Bool) {
        for key in reservedSettings.keys {
            if let value = values[key] {
                runProcess("/usr/bin/defaults", ["write", "com.apple.dock", key] + typed(value), wait: true)
            } else if deleteMissing {
                runProcess("/usr/bin/defaults", ["delete", "com.apple.dock", key], wait: true)
            }
        }
        runProcess("/usr/bin/killall", ["Dock"])
    }

    private static func typed(_ value: Any) -> [String] {
        switch value {
        case let string as String:
            return ["-string", string]
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return ["-bool", number.boolValue ? "true" : "false"] }
            if CFNumberIsFloatType(number) { return ["-float", number.stringValue] }
            return ["-int", number.stringValue]
        default:
            return ["-string", "\(value)"]
        }
    }
}

// MARK: - Unexpected exits

/// Spacebar leaves a note when it quits properly. A watcher process waits for
/// Spacebar to end; with no note (a force quit or a crash), it puts the Dock back.
@MainActor
enum CleanExit {
    private static var folder: URL {
        AppSupport.folder.appendingPathComponent("Running")
    }

    /// One note per process, so a watcher left over from a restart can't
    /// mistake the new copy's state for its own.
    private static func note(for pid: pid_t) -> URL {
        folder.appendingPathComponent("clean-exit-\(pid)")
    }

    static func mark() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: note(for: getpid()).path, contents: nil)
    }

    static func startWatcher() {
        guard let executable = Bundle.main.executablePath else { return }
        let pid = getpid()
        try? FileManager.default.removeItem(at: note(for: pid))
        let script = """
            while /bin/kill -0 "$0" 2>/dev/null; do /bin/sleep 2; done
            if [ -e "$1" ]; then /bin/rm -f "$1"; exit 0; fi
            [ -x "$2" ] && exec "$2" --restore-dock
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, String(pid), note(for: pid).path, executable]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            TaskbarLog.write("Couldn't start the Dock watcher: \(error.localizedDescription)")
        }
    }
}

/// Notices Spacebar being moved to the Trash while it runs, and then puts the
/// Dock back, stops opening at login and quits, so nothing is left behind.
@MainActor
enum TrashWatcher {
    private static var source: DispatchSourceFileSystemObject?

    static func start() {
        let fd = open(Bundle.main.bundlePath, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.rename, .delete], queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                // The folder's path now, wherever it was moved.
                var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
                guard fcntl(fd, F_GETPATH, &buffer) != -1 else { return }
                let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                guard path.contains("/.Trash/") else { return }
                TaskbarLog.write("Spacebar was moved to the Trash: putting the Dock back and quitting")
                DockReserve.restoreIfReserved()
                try? SMAppService.mainApp.unregister()
                NSApp.terminate(nil)
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        Self.source = source
    }

    static func stop() {
        source?.cancel()
        source = nil
    }
}
