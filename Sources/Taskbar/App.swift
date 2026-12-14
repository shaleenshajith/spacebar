import AppKit
import Carbon.HIToolbox
import ServiceManagement

#if !TESTING
@main
#endif
@MainActor
enum TaskbarApp {
    static func main() {
        // Run by the Dock watcher after Spacebar ended without quitting (see CleanExit).
        if CommandLine.arguments.contains("--restore-dock") {
            DockReserve.restoreAfterUnexpectedExit()
            return
        }
        // Settings to or from a file, before anything reads them (see SharedSettings).
        guard SharedSettings.handleCommandLine() else { return }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // No Dock icon and no menu bar of our own: the taskbar is the whole UI.
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let taskbars = TaskbarController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = TaskbarModel.shared
        _ = VolumeModel.shared
        // Reserve the bottom strip so windows stop at the taskbar (see DockReserve),
        // and watch for Spacebar ending without giving it back.
        DockReserve.applyAtLaunch()
        CleanExit.startWatcher()
        TrashWatcher.start()
        taskbars.rebuild()
        TrayWidgets.shared.startServices()
        CopyNote.shared.start()
        DockBadges.shared.start()
        AppResponsiveness.shared.start()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        StartHotKeys.shared.install()

        // `open Spacebar.app --args --open-at-login` turns on Open at Login, as the
        // menu item does. build.sh's install step uses it.
        if CommandLine.arguments.contains("--open-at-login") {
            do {
                // Registered already, say under its old name: register this copy instead.
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
                try SMAppService.mainApp.register()
            } catch {
                TaskbarLog.write("Couldn't turn on Open at Login: \(error.localizedDescription)")
            }
        }
        TaskbarLog.write("Running from \(Bundle.main.bundlePath); open at login: \(TaskbarModel.shared.loginItemStatus); Accessibility: \(WindowManager.isTrusted ? "on" : "off"); Screen Recording: \(Spaces.canReadTitles ? "on" : "off")")

        // `open Spacebar.app --args --request-permissions` shows macOS's prompts for
        // whichever of Accessibility and Screen Recording is off. That adds Spacebar to
        // both lists under its current signature, after `tccutil reset` cleared them.
        // `open Spacebar.app --args --check-tabs` logs what the hover list finds for
        // each app, once the taskbar has read them.
        if CommandLine.arguments.contains("--check-tabs") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { PreviewController.shared.checkTabs() }
        }
        if CommandLine.arguments.contains("--request-permissions") {
            if !WindowManager.isTrusted { WindowManager.requestAccess() }
            if !Spaces.canReadTitles { _ = CGRequestScreenCaptureAccess() }
        }

        // Checks GitHub for a newer Spacebar about once a day (see Updater).
        // `--check-for-updates` checks now, as the menu item does; `--install-update`
        // also installs a newer version without asking.
        Updater.shared.start()
        if CommandLine.arguments.contains("--install-update") {
            Updater.shared.installLatest()
        } else if CommandLine.arguments.contains("--check-for-updates") {
            Updater.shared.checkNow()
        }

        // Lets scripts and other hotkey tools open the Start menu:
        //   osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("local.Taskbar.toggleStartMenu", $(), $(), true)'
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(toggleStartMenu),
            name: Notification.Name("local.Taskbar.toggleStartMenu"),
            object: nil
        )

        SpacebarWindows.shared.showWelcomeIfNeeded()
    }

    /// Quitting gives the Dock back, except when macOS quits Spacebar to log
    /// out, restart or shut down: then it stays tucked away for next time.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == AEEventClass(kCoreEventClass), event.eventID == AEEventID(kAEQuitApplication) {
            let reason = event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue ?? 0
            if reason == 0 { DockReserve.restoreIfReserved() }
            TaskbarLog.write(reason == 0 ? "Asked to quit" : "Quitting for the system (\(reason))")
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        ScreenTimeModel.shared.flush()
        KeepAwakeModel.shared.turnOff()
        CleanExit.mark()
    }

    /// Opening Spacebar again while it runs (from Finder or Spotlight) opens Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SpacebarWindows.shared.showSettings()
        return false
    }

    @objc private func toggleStartMenu() {
        StartMenuController.shared.toggle(on: .underMouse, source: "notification")
    }

    @objc private func screensChanged() {
        StartMenuController.shared.close(reason: "displays changed")
        FlyoutController.shared.closeAll()
        taskbars.rebuild()
    }
}

/// Keys that open the Start menu: Control-Escape (as on Windows), and the Home key.
@MainActor
final class StartHotKeys {
    static let shared = StartHotKeys()
    private static let homeSetting = "homeKeyOpensStart"
    private var controlEscape: GlobalHotKey?
    private var home: GlobalHotKey?

    var homeKeyEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.homeSetting) as? Bool ?? true
    }

    func install() {
        controlEscape = GlobalHotKey(keyCode: kVK_Escape, modifiers: controlKey) {
            StartMenuController.shared.toggle(on: .underMouse, source: "⌃⎋")
        }
        updateHomeKey()
        TaskbarLog.write("Start hot keys: ⌃⎋ \(controlEscape != nil ? "on" : "failed"), Home \(homeKeyEnabled ? (home != nil ? "on" : "failed") : "off")")
    }

    func setHomeKeyEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.homeSetting)
        updateHomeKey()
    }

    /// While on, Home (fn-← on Mac keyboards) opens Start instead of reaching apps.
    private func updateHomeKey() {
        home = nil
        if homeKeyEnabled {
            home = GlobalHotKey(keyCode: kVK_Home, modifiers: 0) {
                StartMenuController.shared.toggle(on: .underMouse, source: "Home key")
            }
        }
    }
}
