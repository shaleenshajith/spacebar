# Spacebar

A Windows-style taskbar for macOS 14 and later. It's a native AppKit + SwiftUI app with no dependencies.

- **Grouped by desktop.** Running apps are grouped by Mission Control desktop, in desktop order. Each desktop is one rounded box: its number, then its apps edge to edge. The number is brighter for the desktop you're on, and the app in front has a flat, full-height fill.
  - An app with windows on several desktops appears in each of those groups.
  - Hidden and minimized apps stay on the desktop they were last on, shown dimmed.
  - Apps with no windows at all come last.
  - Empty desktops show just their number, so switching desktops never adds or removes a box. Click an empty desktop's number to open an app there: type part of its name, and the closest match appears faintly after what you've typed. Press ⇥ or → to accept it, ↑/↓ to pick another match, and ↩ to go to that desktop and open the app. If the app is already open on another desktop, Spacebar opens a new window of it instead of jumping there.
- **Tab and window titles.** Browsers (Safari, Chrome, Brave, Arc, Edge, Firefox and others) and Finder get one button per window, labeled with the current tab or folder. This needs Screen Recording permission (see below); without it, those apps get one button labeled with the app's name.
- **Clicking a button:**
  - An app on another desktop: switches to that desktop and brings that window forward.
  - An app on this desktop: brings it forward. If it's already in front, it minimizes that window (window buttons) or hides the app.
  - A desktop number: switches to that desktop.
- **Hover over a running app** to see its windows and tabs on that desktop. Click one to go to it, or use the × to close it.
  - Browser tabs (Safari, Chrome, Brave, Edge, Vivaldi) are read through AppleScript. The first time you hover over each browser, macOS asks whether Spacebar may control it. If you said no, the list shows a link to change it.
  - Finder, Terminal and other apps with macOS tabs show their tabs through Accessibility.
  - **New Tab** at the bottom opens a tab in that desktop's window. Apps without tabs get **New Window** if their File menu has it.
- **Home button** next to Start: opens your Downloads folder in a new Finder window on the desktop you're on. Right-click it, or the bar, to choose another folder. The first time, macOS asks whether Spacebar may control Finder.
- **Pinned apps** that aren't running sit, icon only, just right of the Home button.
- **Windows stop above the taskbar.** Maximize, zoom and tiling all leave the taskbar's strip free (see below).
- **Start menu**: click the Start button, or press **Home** or **⌃⎋ (Control-Escape)**.
  - It's a single column: search (with the cursor already in it), Pinned, then all apps A–Z.
  - Type to search, use ↑/↓ to move, ↩ to open and ⎋ to clear or close.
  - Reorder pinned apps by dragging them, or right-click one and choose **Move Up** or **Move Down**. The taskbar's pinned icons follow the same order.
  - While Home opens Start, it doesn't reach other apps. Turn it off with **Home Key Opens Start** in the bar's right-click menu.
  - The footer has Documents, Downloads, System Settings and a power menu (Lock, Sleep, Log Out, Restart, Shut Down).
- **Calculator**: the calculator button in the tray, next to the volume.
  - Type with the keyboard or click the keys. Use + − × ÷ (or `*` and `/`), %, brackets and ±. ↩ or = works it out, ⌫ deletes, ⎋ clears and then closes, ⌘C copies the result and ⌘V pastes numbers.
  - The answer is shown as you type.
  - Each calculation finished with = goes into the history at the top, which is kept between launches. Click an entry to use its result again.
- **Stopwatches**: the stopwatch button in the tray. Its badge shows how many stopwatches you have: green while any are running, grey when all are paused.
  - **+** starts a new stopwatch. Run as many as you like at once.
  - Click a stopwatch's name to rename it. ▶/❚❚ pauses and carries on, and ■ finishes it and saves it to history.
  - Right-click a stopwatch to reset it, copy its time, or delete it without saving.
  - History keeps the name, the time and when it ran. Right-click an entry to start it again, copy the time or delete it.
  - Stopwatches keep counting while the Mac sleeps or Spacebar restarts.
- **To Do**: the ticked circle in the tray. Its badge shows how many tasks are left.
  - Type in **Add a task** (it's ready to type in when the list opens) and press ↩.
  - Click the circle to tick a task off. Finished tasks move to **Completed**, which you can fold away or clear.
  - Double-click a task to edit it. Drag tasks to reorder them, or right-click for Move to Top, Move Up and Move Down.
  - Tasks are kept between launches.
- **Pinning:** the calendar, calculator, stopwatch and to-do list each have a pin in their top-right corner. A pinned one stays open on top of your windows. Clicking elsewhere, switching apps or pressing ⎋ doesn't close it; only its own tray button does. It stays pinned the next time you open it, until you click the pin again. Other flyouts open to the left of a pinned one.
- **Tray**:
  - **Volume:** click for a slider and mute, or scroll over the icon to change it.
  - **Time and date:** on one line; click for a calendar. Page through months with ‹ ›, the arrow keys or scrolling.
  - **Show desktop:** the thin strip at the far right.
- **Clicking anywhere on the taskbar** closes an open Start menu or flyout, unless it's pinned. Clicking the button that opened it just closes it.
- **Right-click an app** to see its windows, pin or unpin it, move it left or right, show it in Finder, send it to another desktop, or hide or quit it. Window buttons also have **Close Window**.
- **Send to** › Desktop N moves the app's windows (or just that window) to another desktop on the same display. macOS 26 no longer lets apps move windows between desktops directly, so Spacebar does it the way you would by hand:
  1. It holds the window by an empty part of its title bar.
  2. It presses ⌃→ or ⌃← to carry the window across, and lets go.
  3. It steps back, so you stay where you were.

  It never grabs a tab or a button: it checks with Accessibility what's under the pointer first, and leaves the window alone if there's no safe spot. Needs Accessibility.
- **Right-click the Start button** for quick links like Activity Monitor and Terminal, plus the power menu.
- **Right-click an empty part of the bar** for settings: app names, centered icons, keeping windows above the taskbar, the Home key, opening at login, permissions, restarting and quitting.

## Build and run

Only the Command Line Tools are needed (`xcode-select --install`), not Xcode.

```sh
./scripts/make-signing-identity.sh   # once: a certificate that keeps permissions across rebuilds
./build.sh            # builds build/Spacebar.app
./build.sh run        # builds, then restarts it from build/ in the background
./build.sh install    # builds, copies it to /Applications, then restarts it from there
./build.sh dist       # builds for Apple silicon and Intel, then packs it for sharing in dist/
```

`install` won't replace a different app that happens to be called Spacebar.app.

Spacebar used to be called Taskbar, then Probar. Its bundle ID is still `local.Taskbar`, the project folder and code keep the old name, and so does the signing certificate. That way your settings, pinned apps, to-dos, stopwatches and permissions carry over. Installing over an older Taskbar.app or Probar.app removes that copy and moves Open at Login to Spacebar.app.

To open Spacebar at login, turn on **Open at Login** in the bar's right-click menu, or start it once with `open /Applications/Spacebar.app --args --open-at-login`. Do this from the copy in /Applications, because the login item points at whichever copy turned it on.

## Sharing it

`./build.sh dist` makes a universal build, for Apple silicon and Intel Macs. It packs it twice, each copy with a Read Me First that has the install steps (from `Resources/ReadMeFirst.txt`):

- `dist/Spacebar-<version>.dmg`, a disk image with an Applications shortcut to drag the app onto
- `dist/Spacebar-<version>.zip`
- `dist/Spacebar-<version>.sha256`, with SHA-256 checksums of both

The version is `CFBundleShortVersionString` in `Resources/Info.plist`. Raise it, and `CFBundleVersion`, before packing a new release. `dist/` isn't committed: attach the files to a release on your git host instead.

The app is signed with your local certificate, which other Macs don't trust. The first time someone opens it, macOS blocks it, and they allow it once under System Settings › Privacy & Security › Open Anyway. The read-me walks them through it. Later builds signed with the same certificate keep their permissions when they update. To open without that step, Spacebar would need signing with a Developer ID certificate from the Apple Developer Program, and notarizing by Apple.

## How windows are kept above the taskbar

macOS doesn't let apps reserve screen space. It does keep windows out of the Dock's strip, though. So while **Keep Windows Above the Taskbar** is on (the default), Spacebar does three things:

1. It moves the Dock to the bottom, always shown, with 16 pt icons. That makes the Dock exactly 36 pt tall.
2. It covers the Dock with the taskbar, which is also 36 pt tall.
3. It saves your own Dock settings first. They're put back when you turn the setting off, or when you choose **Quit Spacebar** from its menu.

If you quit Spacebar any other way, for example by force quitting or logging out, the Dock stays at the bottom. Open Spacebar and choose **Quit Spacebar** to put it back.

Only the display with the Dock gets this reserved space.

## Permissions

| Feature | Permission | Asked when |
|---|---|---|
| Window lists in the right-click menu, restoring minimized windows, raising the exact window, closing a window | Accessibility | You choose **Show Window List…** or **Enable Window Lists…** |
| Switching to a desktop when the app you clicked also has windows on this one, and Send to | Accessibility | The first time it's needed |
| Browser tabs in the hover list | Automation (one per browser) | The first time you hover over that browser |
| Home opening a new Finder window | Automation (Finder) | The first time you click Home |
| Tab and window titles on the buttons | Screen Recording | You choose **Show Tab & Window Titles…** |
| Log Out, Restart and Shut Down dialogs | Automation (loginwindow) | The first time you use one |

Grouping by desktop, volume, the calculator and everything else work without permissions.

**Switching desktops.** macOS has no way for an app to say "go to desktop 3". When you click an app on another desktop, Spacebar first asks macOS to bring that app forward, which switches desktops if the app only has windows there. If that's not enough, because the app also has windows on this desktop (Chrome on two desktops, say), Spacebar presses ⌃← or ⌃→ for you, the same as switching by hand. Pressing keys for you needs Accessibility. These shortcuts must also be on in System Settings › Keyboard › Keyboard Shortcuts › Mission Control, which they are by default.

**Screen Recording.** macOS only tells an app the titles of other apps' windows if the app may record the screen. Spacebar reads the titles and nothing else. After you turn it on, choose **Quit & Reopen** when macOS asks, or **Restart Spacebar** from the bar's menu.

**Signing.** macOS remembers these permissions by the app's signature. `scripts/make-signing-identity.sh` creates a self-signed certificate called "Taskbar Local Signing", and `build.sh` signs every build with it, so permissions survive rebuilds. Run the script once on each Mac you build on. Without the certificate, builds are signed ad hoc and lose their permissions every time.

The certificate lives in a keychain of its own, `~/Library/Keychains/taskbar-signing.keychain-db`, not your login keychain. So signing never asks for your password, and other apps never see it. Its password is in `~/Library/Application Support/Taskbar Signing/`, readable only by you. To start over, delete both and run the script again. Builds then have a new certificate, so allow Spacebar's permissions once more. If the password file goes missing, the keychain can't be opened any more and builds fall back to ad hoc signing. Run the script again: it moves the old keychain aside as `taskbar-signing.orphaned-<date>.keychain-db` and makes a new one.

If a permission stops working, reset Spacebar's entry and allow it again:

```sh
tccutil reset Accessibility local.Taskbar
tccutil reset ScreenCapture local.Taskbar
```

## Troubleshooting

Spacebar writes a short log to `~/Library/Logs/Spacebar.log`. It records when the Start menu opens and why it closed, and whether the hot keys were registered. If Home or ⌃⎋ does nothing, another app may already be using that key.

Each launch logs whether Accessibility and Screen Recording are on. If the log says "off" while System Settings shows Spacebar switched on, the entry belongs to an older signature, for example from before the signing certificate was replaced. Switching it on again doesn't help. Clear the old entries, then relaunch Spacebar so it asks again:

```sh
tccutil reset Accessibility local.Taskbar
tccutil reset ScreenCapture local.Taskbar
open -g /Applications/Spacebar.app --args --request-permissions
```

Then switch Spacebar on in both lists. Screen Recording takes effect once Spacebar restarts.

If an app's tabs don't show when you hover over it, restart Spacebar with `open -g /Applications/Spacebar.app --args --check-tabs` (quit it first). It logs what it finds for each app on the taskbar: windows, which of them Accessibility can reach, macOS tabs, and each browser's answers through AppleScript. Browser failures are logged on every hover, even without the option.

## Private APIs

Spaces (desktops) have no public API on macOS. [Spaces.swift](Sources/Taskbar/Spaces.swift) uses the same window-server calls as yabai, AltTab and Hammerspoon to read which desktop each window is on and to focus windows. It loads them at run time, and if a future macOS removes them, the taskbar falls back to one ungrouped list. Locking the screen uses `SACLockScreenImmediate`, the function behind ⌃⌘Q.

## Scripting

To open the Start menu from another tool, for example a hotkey app or Shortcuts:

```sh
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("local.Taskbar.toggleStartMenu", $(), $(), true)'
```

## Layout

| File | What it does |
|---|---|
| `App.swift` | Entry point, the Home and ⌃⎋ hot keys, display changes |
| `TaskbarModel.swift` | Pinned and running apps, desktop groups, click behavior, menus, settings |
| `TaskbarView.swift` | The taskbar window, buttons, desktop groups and tray |
| `Spaces.swift` | Reads desktops and focuses windows across them |
| `DockReserve.swift` | Keeps windows above the taskbar, and saves and restores your Dock settings |
| `StartMenu.swift` | App catalog, search, and the Start menu |
| `Flyout.swift` | The shared popup window, the calendar and the volume flyout |
| `Preview.swift` | The hover list of windows and tabs, and browser tabs through AppleScript |
| `DesktopMover.swift` | Send to: carries windows to another desktop |
| `HomeFolder.swift` | The Home button and its folder |
| `DesktopLauncher.swift` | The search box that opens an app on an empty desktop |
| `Calculator.swift` | The calculator: expression parser, history and keypad |
| `Stopwatch.swift` | Stopwatches and their history |
| `Todo.swift` | The to-do list |
| `Volume.swift` | System volume and mute through CoreAudio |
| `Lucide.swift` | The widgets' icons from Lucide, and the small SVG reader that draws them |
| `WindowManager.swift` | Window lists and raising windows through the Accessibility API |
| `Power.swift` | Lock, sleep, log out, restart, shut down |
| `Support.swift` | Mouse handling, blur, menus built from closures, global hot keys, the log |

All of these live in `Sources/Taskbar/`.

### Icons

The Start and Home buttons, the tray widgets and their flyouts, and the hover list use icons from [Lucide](https://lucide.dev) (lucide-static 1.88.0). Each icon's SVG shapes are copied into `Lucide.swift` and drawn as strokes in the text color, so they follow light and dark mode the way SF Symbols do. To add one, copy the shapes from its SVG on lucide.dev into a new case. Lucide is under the ISC licence, and the icons it took from Feather under MIT. `Resources/Lucide-LICENSE.txt` has both, and `build.sh` copies it into the app.

### Why there's no Package.swift

`build.sh` calls `swiftc` directly. Some Command Line Tools installs ship a SwiftPM manifest library that doesn't match the compiler, plus a stale `usr/include/swift/module.modulemap`, and then every build fails with "redefinition of module 'SwiftBridging'". The script hides that stale file from the compiler with a VFS overlay, so it doesn't need `sudo` and doesn't change system files.
