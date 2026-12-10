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
- **Home button** next to Start: opens your Downloads folder in a new Finder window on the desktop you're on. The first time, macOS asks whether Spacebar may control Finder.
  - Right-click it for your **Finder Favourites**, the folders pinned in Finder's sidebar, in the same order. Choose one to open it in a new Finder window on this desktop too.
  - **Choose Home Folder…** (also in the bar's right-click menu) picks another folder for the button, and **Use Downloads** goes back.
- **Trash button** next to Home: opens the Trash in a new Finder window on the desktop you're on. Hover over it to see how many items are in it. Right-click it for **Empty Trash…**, which asks first, as Finder does.
- **Pinned apps** that aren't running sit, icon only, just right of the Trash button.
- **Badges.** The Dock hides under the taskbar, so Spacebar shows its badges (unread mail, new messages) on the app buttons instead. When a badge appears or its number goes up in an app you're not using, that app's button glows orange until you switch to it. Needs Accessibility.
- **Apps that stop responding** turn grey, say **Not Responding**, and get a red ✕ at the right end of their button. Click the ✕ to force quit the app (Spacebar asks first, because anything unsaved is lost). An app counts as stuck once it has gone five seconds without answering. Right-click any app and hold ⌥ for **Force Quit** too. Needs Accessibility.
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
- **Timer & Pomodoro**: the hourglass in the tray. Its badge shows the minutes left.
  - **Timer:** pick a length, or type one (`10` is ten minutes, `7:30` is minutes and seconds, `1h 15m` works too), then **Start**. Pause, add a minute, or cancel.
  - **Pomodoro:** focus rounds and breaks (25, 5 and 15 minutes to start with, a long break every four rounds). Change the lengths under the ring, and choose whether the next part starts by itself.
  - When time's up, Spacebar chimes and opens the flyout. Both keep time while the Mac sleeps or Spacebar restarts.
- **Clipboard History**: the clipboard in the tray. What you copy (text, links, images, files) is kept, up to 60 items plus anything you pin.
  - Click an item, press ↩ for the first match, or ⌘1 to ⌘9, and Spacebar copies it and pastes it into the app you were in. Turn off **Paste after choosing** to only copy.
  - Search with the field at the top. Right-click an item to pin, copy, show in Finder or remove it.
  - Copied hex colours (#1E6FD9) show a swatch.
  - Passwords and other text that password managers mark as private are never kept. The history is saved in `~/Library/Application Support/Spacebar/Clipboard`.
- **Screen Time**: the bar chart in the tray. How long each app was in front today, with the last seven days as bars; click a day to see its apps. Time stops counting when the screen is locked or asleep, or after five minutes without touching the keyboard or mouse (unless something like a video is keeping the screen on). It counts only while Spacebar runs.
- **About This Mac**: the laptop in the tray. Model, chip, memory, storage, graphics, displays, battery, serial number, uptime, IP address and host name. Click a line to copy it, or the copy button for everything.
- **Snake**: the game controller in the tray. Arrow keys or WASD steer, Space pauses, ↩ starts again. Your best score is kept.
- **Media Controls**: the music note in the tray. Shows what's playing (title, artist, artwork, progress) and has previous, play/pause and next buttons. The buttons press the keyboard's media keys for you, so they work with music apps, browsers and video players alike. Needs Accessibility.
- **Keep Awake**: the cup in the tray, coloured while it's on. Keeps the Mac awake for 15 minutes to 4 hours, or until you turn it off, with or without keeping the screen on. Quitting Spacebar lets the Mac sleep again.
- **Dark Mode Switch**: the moon (or sun) in the tray switches macOS between light and dark mode in one click. The first time, macOS asks whether Spacebar may control System Events.
- **Pinning:** every flyout has a pin in its top-right corner. A pinned one stays open on top of your windows. Clicking elsewhere, switching apps or pressing ⎋ doesn't close it; only its own tray button does. It stays pinned the next time you open it, until you click the pin again. Other flyouts open to the left of a pinned one.
- **Tray**:
  - **Volume:** click for a slider and mute, or scroll over the icon to change it.
  - **Time and date:** on one line; click for a calendar. Page through months with ‹ ›, the arrow keys or scrolling.
    - **World Clock** under the calendar shows the time in other cities as text. **+** adds a city (type its name), and hovering over one shows a ✕ to remove it. Right-click to move cities up or down.
    - **Time calculator:** the clock button at the top swaps the calendar for it. Type things like `9:00 am to 5:30 pm` (8:30, or 8.5 hours), `1:45 + 2:30`, `now + 90 min`, `9am + 7.5h` or `1:15 × 4`. A time of day has am/pm or sits beside "to"; anything else with a colon is a length of time.
  - **Show desktop:** the thin strip at the far right.
- **Clicking anywhere on the taskbar** closes an open Start menu or flyout, unless it's pinned. Clicking the button that opened it just closes it.
- **Right-click an app** to see its windows, pin or unpin it, move it left or right, show it in Finder, send it to another desktop, or hide or quit it. Window buttons also have **Close Window**.
- **Send to** › Desktop N moves the app's windows (or just that window) to another desktop on the same display. macOS 26 no longer lets apps move windows between desktops directly, so Spacebar does it the way you would by hand:
  1. It holds the window by an empty part of its title bar.
  2. It presses ⌃→ or ⌃← to carry the window across, and lets go.
  3. It steps back, so you stay where you were.

  It never grabs a tab or a button: it checks with Accessibility what's under the pointer first, and leaves the window alone if there's no safe spot. Needs Accessibility.
- **Right-click the Start button** for quick links like Activity Monitor and Terminal, plus the power menu.
- **Right-click an empty part of the bar** for quick settings (app names, centered icons, keeping windows above the taskbar, the Home key, opening at login), **Spacebar Settings…**, **Add or Remove Widgets…**, **About Spacebar**, **Check for Updates…**, restarting and quitting.
- **Settings** has four tabs:
  - **General:** the same settings as the right-click menu, plus the Home folder, updates and **Uninstall…**.
  - **Widgets:** switch each tray widget on or off, and clear the clipboard history or screen time.
  - **Permissions:** whether Accessibility and Screen Recording are on, with a button for each.
  - **About:** the version, Check for Updates, the welcome window, and the log.

  Opening Spacebar again while it runs (from Finder or Spotlight) also opens Settings.
- **The first time** Spacebar opens without its permissions, a welcome window lists them, with a tick as each one is turned on.
- **VoiceOver** reads the taskbar's buttons by name, with their badges and state, and can click them or open their menus.
- **Updates.** Once a day Spacebar asks GitHub whether there's a newer version. If there is, it shows what's new and offers **Install and Relaunch**: it downloads the update, checks that it's signed with Spacebar's own certificate, swaps it in and restarts, keeping your settings and permissions. **Check for Updates…** is in the bar's right-click menu and in Settings, where you can also turn the daily check off.

## Build and run

Only the Command Line Tools are needed (`xcode-select --install`), not Xcode.

```sh
./scripts/make-signing-identity.sh   # once: a certificate that keeps permissions across rebuilds (see Signing)
./build.sh            # builds build/Spacebar.app
./build.sh run        # builds, then restarts it from build/ in the background
./build.sh install    # builds, copies it to /Applications, then restarts it from there
./build.sh dist       # builds for Apple silicon and Intel, then packs it for sharing in dist/
./build.sh test       # builds and runs the tests in Tests/
```

`install` won't replace a different app that happens to be called Spacebar.app.

Spacebar used to be called Taskbar, then Probar. Its bundle ID is still `local.Taskbar`, the project folder and code keep the old name, and so does the signing certificate. That way your settings, pinned apps, to-dos, stopwatches and permissions carry over. Installing over an older Taskbar.app or Probar.app removes that copy and moves Open at Login to Spacebar.app.

To open Spacebar at login, turn on **Open at Login** in the bar's right-click menu, or start it once with `open /Applications/Spacebar.app --args --open-at-login`. Do this from the copy in /Applications, because the login item points at whichever copy turned it on.

## Releases

GitHub builds, signs and publishes releases on one of its Macs, with [.github/workflows/release.yml](.github/workflows/release.yml). To publish a new version:

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist`, and `CFBundleVersion` by one.
2. Add a `## <version>` section at the top of [CHANGELOG.md](CHANGELOG.md). It becomes the release notes, and it's what Spacebar shows when it offers the update.
3. Commit and push, then run `scripts/release.sh`. It checks those steps, tags the commit (for example `v1.2`) and pushes the tag.

GitHub then runs the tests, builds for Apple silicon and Intel, checks the signature, and publishes `Spacebar-<version>.dmg`, `.zip` and `.sha256` as a release. Within a day, every copy of Spacebar offers it. To try a build without publishing it, run the workflow by hand (Actions › Release › Run workflow): its files stay under that run for a week.

`./build.sh dist` makes the same files on your Mac, in `dist/` (not committed). Each has a Read Me First with the install steps, from `Resources/ReadMeFirst.txt`.

### Signing

Every release is signed with one self-signed certificate, "Taskbar Local Signing", made once by `scripts/make-signing-identity.sh` and valid until December 2036. It lives in a keychain of its own, `~/Library/Keychains/taskbar-signing.keychain-db`, and that keychain's password is in `~/Library/Application Support/Taskbar Signing/keychain-password`. Because every release carries the same signature:

- macOS keeps Spacebar's permissions when it updates.
- The updater installs only builds signed with it (see [scripts/signing-requirement.txt](scripts/signing-requirement.txt)), so nobody else can publish an update.

GitHub keeps the keychain and its password as two encrypted Actions secrets, `SIGNING_KEYCHAIN` and `SIGNING_KEYCHAIN_PASSWORD`, which `scripts/upload-signing-secrets.sh` sets. Only workflows started by a tag, or by someone who can change the repo, can read them. Pull requests from forks can't, and GitHub never shows them again.

To sign on another Mac, copy the keychain file and its password there, then run `scripts/import-signing-keychain.sh path/to/taskbar-signing.keychain-db`. It checks that the keychain holds Spacebar's certificate. Keep both in a password manager as a backup, and never put them in the repo. Don't run `make-signing-identity.sh` on a second Mac: it would make a new certificate, whose builds the updater refuses and which people would have to grant permissions to again.

Other Macs don't trust a self-signed certificate, so the first time someone opens Spacebar, macOS blocks it until they choose Open Anyway under System Settings › Privacy & Security. The read-me and the release notes walk them through it, and updates don't ask again. To skip that step, Spacebar would need a Developer ID certificate from the Apple Developer Program, and notarizing by Apple.

## How windows are kept above the taskbar

macOS doesn't let apps reserve screen space. It does keep windows out of the Dock's strip, though. So while **Keep Windows Above the Taskbar** is on (the default), Spacebar does three things:

1. It moves the Dock to the bottom, always shown, with 16 pt icons. That makes the Dock exactly 36 pt tall.
2. It covers the Dock with the taskbar, which is also 36 pt tall.
3. It saves your own Dock settings first. They're put back when you turn the setting off, or when you choose **Quit Spacebar** from its menu.

Logging out, restarting and shutting down leave the Dock tucked away, ready for next time. Quitting Spacebar any other way puts it back. That includes **Quit** from Activity Monitor, `osascript -e 'quit app "Spacebar"'`, and force quits and crashes. For those last two, Spacebar starts a small watcher process when it launches. If Spacebar ends without leaving a note that it quit properly, the watcher runs `Spacebar --restore-dock`, which puts the Dock back unless Spacebar is running again. `build.sh run` and `install` leave that note before they stop the old copy, so rebuilding doesn't make the Dock jump. Moving Spacebar to the Trash while it runs also puts the Dock back, turns off Open at Login and quits.

Only the display with the Dock gets this reserved space.

## Permissions

| Feature | Permission | Asked when |
|---|---|---|
| Window lists in the right-click menu, restoring minimized windows, raising the exact window, closing a window | Accessibility | You choose **Show Window List…** or **Enable Window Lists…** |
| Switching to a desktop when the app you clicked also has windows on this one, and Send to | Accessibility | The first time it's needed |
| Browser tabs in the hover list | Automation (one per browser) | The first time you hover over that browser |
| Home, Finder Favourites and Trash opening a new Finder window, and Empty Trash | Automation (Finder) | The first time you click Home or Trash |
| Tab and window titles on the buttons | Screen Recording | You choose **Show Tab & Window Titles…** |
| Log Out, Restart and Shut Down dialogs | Automation (loginwindow) | The first time you use one |
| Badges on app buttons, Not Responding and its ✕ | Accessibility | Settings › Permissions |
| Media buttons, and pasting from Clipboard History | Accessibility (to press keys) | The first time you use one |
| Dark Mode Switch | Automation (System Events) | The first time you click it |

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

A few widgets lean on things macOS doesn't document:

- **Badges** come from the Dock's `AXStatusLabel` attribute, read through Accessibility.
- **What's playing:** since macOS 15.4, apps can't ask the MediaRemote framework themselves. macOS's own script runner (`osascript`) still may, so [Media.swift](Sources/Taskbar/Media.swift) runs a short JavaScript there that reads `MRNowPlayingRequest`. If a later macOS closes that too, the flyout says so, and the buttons keep working.
- **Not responding:** there's no public "is this app stuck" call, so Spacebar asks each app a trivial Accessibility question with a half-second timeout (see [NotResponding.swift](Sources/Taskbar/NotResponding.swift)).

## Your data

Spacebar keeps its settings, pinned apps, to-dos, stopwatches, timers and Snake score in its preferences (`local.Taskbar`). Clipboard history and screen time are in `~/Library/Application Support/Spacebar`. The only thing that goes online is the update check: once a day, unless you turn it off in Settings › General, Spacebar asks `api.github.com` for the newest release, and the request carries only Spacebar's version number. To try things without touching that folder, start Spacebar with the environment variable `SPACEBAR_SUPPORT_DIR` set to another folder.

## Uninstalling

Choose **Uninstall…** in Settings › General. Spacebar puts your Dock back, turns off Open at Login, resets its permissions, deletes its preferences, clipboard history, screen time and log, then moves itself to the Trash and quits. Dragging it to the Trash while it runs also gives the Dock back.

## Tests

`./build.sh test` builds Spacebar's code together with `Tests/SpacebarTests.swift` (with `-D TESTING`, which leaves out the app's entry point) and runs them. No Xcode is needed. They cover:

- reading browser tab lists and pairing browser windows with the window server's
- picking favicons from a sample Chromium icon database
- reading every Lucide icon
- the time calculator and typed timer lengths
- countdown runs
- Snake's rules
- which clipboard contents are kept, and hex colours
- splitting screen time at midnight
- what counts as a new badge
- which versions count as newer, reading GitHub's release, and the signature an update needs

## Scripting

To open the Start menu from another tool, for example a hotkey app or Shortcuts:

```sh
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("local.Taskbar.toggleStartMenu", $(), $(), true)'
```

Starting Spacebar with `--check-for-updates` checks for updates as the menu item does, and `--install-update` also installs a newer version without asking. Both apply when Spacebar starts, not to a copy that's already running:

```sh
open /Applications/Spacebar.app --args --install-update
```

## Layout

| File | What it does |
|---|---|
| `App.swift` | Entry point, the Home and ⌃⎋ hot keys, display changes, quitting |
| `TaskbarModel.swift` | Pinned and running apps, desktop groups, click behavior, menus, settings |
| `TaskbarView.swift` | The taskbar window, buttons, desktop groups and tray |
| `Spaces.swift` | Reads desktops and focuses windows across them |
| `DockReserve.swift` | Keeps windows above the taskbar, saves and restores your Dock settings, and puts them back after a force quit or crash |
| `DockBadges.swift` | Dock badges on the app buttons, and the attention glow |
| `NotResponding.swift` | Spots stuck apps, and the ✕ that force quits them |
| `Settings.swift` | The Settings, Welcome and About windows, and uninstalling |
| `Updater.swift` | Checks GitHub for a newer version, then downloads, checks and installs it |
| `Widgets.swift` | The list of tray widgets and which are shown, plus pieces the flyouts share |
| `StartMenu.swift` | App catalog, search, and the Start menu |
| `Flyout.swift` | The shared popup window, the calendar and the volume flyout |
| `Preview.swift` | The hover list of windows and tabs, and browser tabs through AppleScript |
| `DesktopMover.swift` | Send to: carries windows to another desktop |
| `HomeFolder.swift` | The Home button and its folder |
| `DesktopLauncher.swift` | The search box that opens an app on an empty desktop |
| `Calculator.swift` | The calculator: expression parser, history and keypad |
| `Stopwatch.swift` | Stopwatches and their history |
| `Todo.swift` | The to-do list |
| `Countdown.swift` | Timer & Pomodoro |
| `Clipboard.swift` | Clipboard History |
| `ScreenTime.swift` | Screen Time: counting and the weekly chart |
| `DeviceInfo.swift` | About This Mac |
| `Snake.swift` | Snake: the rules and the board |
| `Media.swift` | What's playing, and the media keys |
| `KeepAwake.swift` | Keep Awake, and the Dark Mode Switch |
| `WorldClock.swift` | The world clock under the calendar |
| `TimeCalculator.swift` | The time calculator: reading times and lengths, and its view |
| `Volume.swift` | System volume and mute through CoreAudio |
| `Lucide.swift` | The widgets' icons from Lucide, and the small SVG reader that draws them |
| `WindowManager.swift` | Window lists and raising windows through the Accessibility API |
| `Power.swift` | Lock, sleep, log out, restart, shut down |
| `Support.swift` | Mouse handling, blur, menus built from closures, global hot keys, the log |

All of these live in `Sources/Taskbar/`. The signing and release scripts are in `scripts/`, and the release workflow is in `.github/workflows/`.

### Icons

The Start and Home buttons, the tray widgets and their flyouts, Settings, and the hover list use icons from [Lucide](https://lucide.dev) (lucide-static 1.88.0). Each icon's SVG shapes are copied into `Lucide.swift` and drawn as strokes in the text color, so they follow light and dark mode the way SF Symbols do. To add one, copy the shapes from its SVG on lucide.dev into a new case. Lucide is under the ISC license, and the icons it took from Feather under MIT. `Resources/Lucide-LICENSE.txt` has both, and `build.sh` copies it into the app.

### Why there's no Package.swift

`build.sh` calls `swiftc` directly. Some Command Line Tools installs ship a SwiftPM manifest library that doesn't match the compiler, plus a stale `usr/include/swift/module.modulemap`, and then every build fails with "redefinition of module 'SwiftBridging'". The script hides that stale file from the compiler with a VFS overlay, so it doesn't need `sudo` and doesn't change system files.

## License

Spacebar is under the MIT license: see [LICENSE](LICENSE). The Lucide icons keep their own ISC and MIT licenses, in `Resources/Lucide-LICENSE.txt`.
