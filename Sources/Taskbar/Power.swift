import AppKit

/// Lock, sleep, log out, restart and shut down.
/// Log out, restart and shut down show macOS's own confirmation dialog.
@MainActor
enum Power {
    static func addItems(to menu: NSMenu) {
        menu.addAction("Lock Screen", symbol: "lock") { run(lock) }
        menu.addAction("Sleep", symbol: "moon") { run(sleep) }
        menu.addItem(.separator())
        menu.addAction("Log Out…", symbol: "rectangle.portrait.and.arrow.right") { run { loginWindow("logo") } }
        menu.addAction("Restart…", symbol: "arrow.clockwise") { run { loginWindow("rrst") } }
        menu.addAction("Shut Down…", symbol: "power") { run { loginWindow("rsdn") } }
    }

    static func menu() -> NSMenu {
        let menu = NSMenu()
        addItems(to: menu)
        return menu
    }

    private static func run(_ action: () -> Void) {
        StartMenuController.shared.close(reason: "power menu")
        action()
    }

    static func sleep() {
        runProcess("/usr/bin/pmset", ["sleepnow"])
    }

    static func lock() {
        // SACLockScreenImmediate is what the Control-Command-Q shortcut uses.
        typealias LockFunction = @convention(c) () -> Int32
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        if let handle = dlopen(path, RTLD_LAZY), let symbol = dlsym(handle, "SACLockScreenImmediate") {
            _ = unsafeBitCast(symbol, to: LockFunction.self)()
        } else {
            runProcess("/usr/bin/pmset", ["displaysleepnow"])
        }
    }

    /// Asks loginwindow to show its standard Log Out / Restart / Shut Down dialog.
    private static func loginWindow(_ eventCode: String) {
        runProcess("/usr/bin/osascript", ["-e", "tell application \"loginwindow\" to «event aevt\(eventCode)»"])
    }
}
