import AppKit

/// macOS gives apps no way to reserve screen space, but it does keep windows out
/// of the Dock's strip: maximize, zoom and tiling all stop above it. So, while this
/// is on, the Dock sits at the bottom, small and always shown, hidden right under
/// the taskbar. Your own Dock settings are saved first and put back when this is
/// turned off or when you quit Spacebar from its menu.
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
