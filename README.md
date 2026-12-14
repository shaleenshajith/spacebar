# Spacebar

A Windows-style taskbar for macOS 14 and later. It's a native AppKit + SwiftUI app with no dependencies.

- **Grouped by desktop.** Running apps are grouped by Mission Control desktop, in desktop order. Each desktop is one rounded box: its number, then its apps edge to edge. The number is brighter for the desktop you're on, and the app in front has a flat, full-height fill.
  - An app with windows on several desktops appears in each of those groups.
  - Hidden and minimized apps stay on the desktop they were last on, shown dimmed.
  - Apps with no windows at all come last. Apps made for the menu bar (Tailscale, Creative Cloud) get a button only while one of their windows is open or minimized, even if they stay in the Dock after it closes.
  - Empty desktops show just their number, so switching desktops never adds or removes a box. Click an empty desktop's number to open an app there: type part of its name, and the closest match appears faintly after what you've typed. Press ⇥ or → to accept it, ↑/↓ to pick another match, and ↩ to go to that desktop and open the app. If the app is already open on another desktop, Spacebar opens a new window of it instead of jumping there.
- **Tab and window titles.** Browsers (Safari, Chrome, Brave, Arc, Edge, Firefox and others) and Finder get one button per window, labeled with the current tab or folder. This needs Screen Recording permission (see below); without it, those apps get one button labeled with the app's name.
- **Clicking a button:**
  - An app on another desktop: switches to that desktop and brings that window forward.
  - An app on this desktop: brings it forward. If it's already in front, it minimizes that window (window buttons) or hides the app.
  - A desktop number: switches to that desktop.
- **Drop files on an app's button** to open them with that app, as on the Dock. Hold them over the button for a moment and that app or window comes forward, so you can drop them into it.
- **Hover over a running app** to see its windows and tabs on that desktop. Click one to go to it, or use the × to close it.
  - Browser tabs (Safari, Chrome, Brave, Edge, Vivaldi) are read through AppleScript. The first time you hover over each browser, macOS asks whether Spacebar may control it. If you said no, the list shows a link to change it.
  - Finder, Terminal and other apps with macOS tabs show their tabs through Accessibility.
  - **New Tab** at the bottom opens a tab in that desktop's window. Apps without tabs get **New Window** if their File menu has it.
- **Home button** next to Start: opens your Downloads folder in a new Finder window on the desktop you're on. The first time, macOS asks whether Spacebar may control Finder.
  - Rest the pointer on it, or right-click it, for your **Finder Favourites**, the folders pinned in Finder's sidebar, in the same order. Choose one to open it in a new Finder window on this desktop too.
  - What resting the pointer shows is a flyout that looks like the right-click menu. Unlike a menu, it closes when the pointer moves away, and clicking Home still opens the folder.
  - **Choose Home Folder…** (also in the bar's right-click menu) picks another folder for the button, and **Use Downloads** goes back.
- **Trash button** next to Home: opens the Trash in a new Finder window on the desktop you're on. Hover over it to see how many items are in it. Right-click it for **Empty Trash…**, which asks first, as Finder does. Drop files on it to move them to the Trash (Finder moves them, so Put Back works), or a disk to eject it.
- **Pinned apps** that aren't running sit, icon only, just right of the Trash button.
- **Badges.** The Dock hides under the taskbar, so Spacebar shows its badges (unread mail, new messages) on the app buttons instead. When a badge appears or its number goes up in an app you're not using, that app's button glows orange until you switch to it. Needs Accessibility.
- **Apps that stop responding** turn grey, say **Not Responding**, and get a red ✕ at the right end of their button. Click the ✕ to force quit the app (Spacebar asks first, because anything unsaved is lost). An app counts as stuck once it has gone five seconds without answering. Right-click any app and hold ⌥ for **Force Quit** too. Needs Accessibility.
- **Windows stop above the taskbar.** Maximize, zoom and tiling all leave the taskbar's strip free (see below).
- **Start menu**: rest the pointer on the Start button, click it, or press **Home** or **⌃⎋ (Control-Escape)**.
  - Resting the pointer opens it without the keyboard, so passing over the button never takes your typing, and it closes when the pointer moves away. Click the Start button, press Home or ⌃⎋, or click into the menu to keep it open and type a search.
  - It's a single column: search (with the cursor already in it), Pinned, then all apps A–Z.
  - All apps are the apps in Applications (yours and the Mac's), up to three folders down, so ones like Creative Cloud in Utilities › Adobe Creative Cloud › ACC are there too. Helpers that never show a window are left out.
  - Right-click an app and choose **Hide from Start** to leave it out of the list and search, say an uninstaller. Settings › General lists what's hidden, with **Show All**.
  - Type to search, use ↑/↓ to move, ↩ to open and ⎋ to clear or close.
  - Reorder pinned apps by dragging them, or right-click one and choose **Move Up** or **Move Down**. The taskbar's pinned icons follow the same order.
  - While Home opens Start, it doesn't reach other apps. Turn it off with **Home Key Opens Start** in the bar's right-click menu.
  - The footer has Documents, Downloads, System Settings and a power menu (Lock, Sleep, Log Out, Restart, Shut Down).
- **Hidden widgets:** when some widgets are turned off, an arrow (**^**) at the start of the tray shows them as tiles, as in Windows. Rest the pointer on it, or click it to keep it open. Choose a tile to open that widget, or right-click one to put it back in the tray. **Choose Widgets…** opens Settings › Widgets.
- **Tray widgets** (below): rest the pointer on one to see its flyout, which closes when the pointer leaves. Click the widget to keep the flyout open, and click again or press ⎋ to close it. Drag a widget along the tray to move it, or right-click it for **Move Left**, **Move Right** and **Remove from the Tray**. The clock's calendar works the same way.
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
- **Weather**: the weather and temperature in the tray. Rest the pointer on it for the next six hours and the next six days, with humidity, wind, sunrise and sunset; click to keep the forecast open. It starts with the city in your Mac's time zone (Melbourne for Australia/Melbourne); choose another with the map pin at the top of the forecast. Degrees follow Language & Region in System Settings. Forecasts are from [Open-Meteo](https://open-meteo.com), every half hour.
- **To Do**: the ticked circle in the tray. Its badge shows how many tasks are left.
  - Type in **Add a task** (it's ready to type in when the list opens) and press ↩.
  - Click the circle to tick a task off. Finished tasks move to **Completed**, which you can fold away or clear.
  - Double-click a task to edit it. Drag tasks to reorder them, or right-click for Move to Top, Move Up and Move Down.
  - Tasks are kept between launches.
- **Timer & Pomodoro**: the hourglass in the tray. Its badge shows the minutes left.
  - **Timer:** pick a length, or type one (`10` is ten minutes, `7:30` is minutes and seconds, `1h 15m` works too), then **Start**. Pause, add a minute, or cancel.
  - **Pomodoro:** focus rounds and breaks (25, 5 and 15 minutes to start with, a long break every four rounds). Change the lengths under the ring, and choose whether the next part starts by itself.
  - When time's up, Spacebar chimes and opens the flyout. Both keep time while the Mac sleeps or Spacebar restarts.
- **Copy note**: when you copy something, a small note in the bottom-right corner, above the tray, shows what: the text, cut to two lines, the file names with an icon, the picture, or a colour swatch for a hex colour. It goes after ten seconds, when you paste with ⌘V, or when you click it; rest the pointer on it to keep it. Passwords and other private copies never show, and nothing is kept. Turn it off in Settings › General. Closing on ⌘V uses the Accessibility permission; without it the note just times out.
- **Code Scanner**: the scan icon in the tray. Choose **Screen** to read every QR code and barcode on your screens, **Area** to drag over part of the screen (or press Space and click a window), or **Clipboard** for a copied picture or picture files copied in Finder. It finds every code at once, numbers each on a small copy of the picture, and says what it is: a link, a Wi-Fi network, an email, a phone number, a text message, a place, a contact, an event or plain text. Open a link, write the email, call, show the place in Maps, or add the contact or event, but only when you click; copy what a code says, a Wi-Fi password, or all of them at once. QR, Micro QR, Aztec, Data Matrix, PDF417, EAN, UPC, Code 128, Code 39 and the other kinds macOS reads. Codes are read on this Mac by macOS's Vision; nothing is sent anywhere or kept. Screen and Area need Screen Recording.
- **Clipboard History**: the clipboard in the tray. What you copy (text, links, images, files) is kept, up to 60 items plus anything you pin.
  - Click an item, press ↩ for the first match, or ⌘1 to ⌘9, and Spacebar copies it and pastes it into the app you were in. Turn off **Paste after choosing** to only copy.
  - Search with the field at the top. Right-click an item to pin, copy, show in Finder or remove it.
  - Copied hex colours (#1E6FD9) show a swatch.
  - Passwords and other text that password managers mark as private are never kept. The history is saved in `~/Library/Application Support/Spacebar/Clipboard`.
- **Screen Time**: how long you've been at the Mac this session, in the tray, such as `1h 23m`. A session starts when the Mac wakes or unlocks, or when you come back after five minutes away. The flyout shows how long each app was in front:
  - **Day**: the last seven days as bars, with this session beside today's total. Click a day to see its apps.
  - **Week**: the last eight weeks, with the daily average. Weeks start on the day Language & Region says.
  - **Year**: this year's months, with the daily average. Click a month to see it alone, and click it again for the whole year.
  - Time stops counting when the screen is locked or asleep, or after five minutes without touching the keyboard or mouse (unless something like a video is keeping the screen on). It counts only while Spacebar runs, and is kept for two years.
- **About This Mac**: the laptop in the tray. Model, chip, memory, storage, graphics, displays, battery, serial number, uptime, IP address and host name. Click a line to copy it, or the copy button for everything.
- **System Monitor**: the ring in the tray. Its four quarters, clockwise from the top right, are CPU, memory, disk and GPU, each green, yellow, orange or red as it gets busier or fuller.
  - CPU and GPU turn yellow at 60% busy, orange at 80% and red at 90%. Memory goes by macOS's memory pressure, as Activity Monitor does (yellow when nearly all memory is used but there's no pressure yet). The disk turns yellow when 80% full, orange at 90% and red at 95%. GPU is grey on a Mac that doesn't report it.
  - Rest the pointer on the ring to see the figures: a bar for each, network speed, and the three processes using the most CPU. Click the ring to keep the flyout open; click again to close it.
  - Right-click an app in its list to force quit it, or use **Open Activity Monitor**. It reads every 5 seconds, or every 2 while it's open.
- **Snake**: the game controller in the tray. Arrow keys or WASD steer, Space pauses, ↩ starts again. Your best score is kept.
- **Media Controls**: the music note in the tray. Shows what's playing (title, artist, artwork, progress) and has previous, play/pause and next buttons. The buttons press the keyboard's media keys for you, so they work with music apps, browsers and video players alike. Needs Accessibility.
- **Keep Awake**: the cup in the tray, coloured while it's on. Keeps the Mac awake for 15 minutes to 4 hours, or until you turn it off, with or without keeping the screen on. Quitting Spacebar lets the Mac sleep again.
- **Force Quit**: the octagon with a ✕ in the tray. The open apps, with any that aren't responding first (the badge counts them). Point at an app for its **Force Quit** button (**Relaunch** for Finder); Spacebar asks first. **Force Quit Applications…** at the bottom opens macOS's own window. macOS ignores a ⌥⌘⎋ that doesn't come from the keyboard, so Spacebar chooses Force Quit… from the Apple menu for you, which needs Accessibility.
- **Dark Mode Switch**: the moon (or sun) in the tray switches macOS between light and dark mode in one click. The first time, macOS asks whether Spacebar may control System Events.
- **Pinning:** clicking a widget or the clock pins its flyout open, and so does the pin in the flyout's top-right corner. A pinned flyout stays open on top of your windows: clicking elsewhere or switching apps doesn't close it. Clicking its button again or pressing ⎋ does, and the next time it opens it closes when the pointer leaves. Other flyouts open to the left of a pinned one.
- **Tray**:
  - **Volume:** click for a slider and mute, or scroll over the icon to change it.
  - **Time and date:** on one line; rest the pointer on it for a calendar, and click to keep it open. Page through months with ‹ ›, the arrow keys or scrolling.
    - **World Clock** under the calendar shows the time in other cities as text. **+** swaps the calendar for a search: type any city or town, such as Thrissur, or a country or time zone, such as India or IST, then click one or choose it with the arrow keys and Return. Each match shows its time now. A slip in the spelling still finds it (Thirssur, Melborne). Hovering over a city shows a ✕ to remove it; right-click to move it up or down.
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
  - **General:** the same settings as the right-click menu, plus the Home folder, apps hidden from Start, **Export…** and **Import…** to copy settings to another Mac, updates and **Uninstall…**.
  - **Widgets:** switch each tray widget on or off, put them back in their first order with **Reset Order**, and clear the clipboard history or screen time. To start with, only To Do and Volume are on.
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

## Installing on other Macs

[scripts/deploy.sh](scripts/deploy.sh) installs or updates Spacebar over SSH, built from this folder:

```sh
scripts/deploy.sh pro-mac-1 pro-mac-2           # install or update
scripts/deploy.sh --my-settings pro-mac-1       # ...with this Mac's settings
scripts/deploy.sh --settings FILE pro-mac-1     # ...with settings from Settings › General › Export…
```

Each Mac is a host `ssh` can log in to with a key (from `~/.ssh/config`, say), as the person who uses that Mac, and they must be logged in. The script builds for Apple silicon and Intel and refuses a build that isn't signed with Spacebar's certificate, since that would lose its permissions and updates. On each Mac it checks the signature again, quits the running copy without moving the Dock, swaps in the new one and starts it. A first install also turns on Open at Login, and someone at that Mac then allows Accessibility and Screen Recording. Updates keep their permissions. Once it's installed, Spacebar also updates itself from GitHub releases.

Settings are what's on the bar and how it behaves: pinned apps, widgets, the Home folder, the Home key, apps hidden from Start, keeping windows above the taskbar, world clocks and the update check. Never to-dos, stopwatches, timers, the clipboard or screen time. A pinned app that isn't installed on the other Mac stays off its bar.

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
| Home, Finder Favourites and Trash opening a new Finder window, Empty Trash, and files dropped on the Trash | Automation (Finder) | The first time you click Home or Trash |
| Tab and window titles on the buttons | Screen Recording | You choose **Show Tab & Window Titles…** |
| Scanning the screen or an area in the Code Scanner | Screen Recording | The first time you scan |
| Log Out, Restart and Shut Down dialogs | Automation (loginwindow) | The first time you use one |
| Badges on app buttons, Not Responding and its ✕ | Accessibility | Settings › Permissions |
| Media buttons, pasting from Clipboard History, and Force Quit Applications… in the Force Quit widget | Accessibility (to press keys, or choose the Apple menu's Force Quit…) | The first time you use one |
| Dark Mode Switch | Automation (System Events) | The first time you click it |

Grouping by desktop, volume, the calculator and everything else work without permissions.

**Switching desktops.** macOS has no way for an app to say "go to desktop 3". When you click an app on another desktop, Spacebar first asks macOS to bring that app forward, which switches desktops if the app only has windows there. If that's not enough, because the app also has windows on this desktop (Chrome on two desktops, say), Spacebar presses ⌃← or ⌃→ for you, the same as switching by hand. Pressing keys for you needs Accessibility. These shortcuts must also be on in System Settings › Keyboard › Keyboard Shortcuts › Mission Control, which they are by default.

**Screen Recording.** macOS only tells an app the titles of other apps' windows if the app may record the screen. For window titles, Spacebar reads the titles and nothing else. The Code Scanner looks at the screen only when you choose Screen or Area, reads the codes on this Mac, and keeps no picture. The first scan may bring up macOS's own question about letting Spacebar see the screen directly, without its window picker: choose **Allow**. After you turn it on, choose **Quit & Reopen** when macOS asks, or **Restart Spacebar** from the bar's menu.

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

Spacebar keeps its settings, pinned apps, to-dos, stopwatches, timers and Snake score in its preferences (`local.Taskbar`). Clipboard history and screen time are in `~/Library/Application Support/Spacebar`. Two things go online. The update check: once a day, unless you turn it off in Settings › General, Spacebar asks `api.github.com` for the newest release, and the request carries only Spacebar's version number. And Open-Meteo: the Weather widget, only while it's in the tray, sends the chosen city's latitude and longitude to `api.open-meteo.com` every half hour for its forecast; to start, it searches for the city in your Mac's time zone's name. What you type when choosing the Weather widget's city or adding a world clock goes to `geocoding-api.open-meteo.com`, which finds the place. Countries, time zones and the cities they're named after are found without going online. The Code Scanner reads codes on this Mac and sends nothing; a code's link opens only when you click Open. Open-Meteo's free service is for non-commercial use; see [its terms](https://open-meteo.com/en/terms). To try things without touching that folder, start Spacebar with the environment variable `SPACEBAR_SUPPORT_DIR` set to another folder.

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
- splitting screen time at midnight, its weeks, months and daily averages, and carrying on a session when Spacebar restarts
- what counts as a new badge
- which versions count as newer, reading GitHub's release, and the signature an update needs
- the Home menu of Finder favourites, and counting what's in the Trash
- which widgets are on to start with, the order you drag them into, and which apps are made for the menu bar
- reading settings files, keeping only the shared settings
- System Monitor's CPU, memory and network arithmetic, reading the process list, and the ring's colours
- reading Open-Meteo's forecasts and city search, guessing the city from the time zone, and the weather's words and icons
- finding a place despite a slip in its spelling
- the copy note's text, links and file names
- what a scanned code means (links, Wi-Fi, email, phone, messages, places, contacts, events, two-factor setup), the tiles a big picture is scanned in, one row per code in reading order, and finding every code in a made-up screen with Vision, a small one too
- the world clock's search by city, country and abbreviation, the clocks saved by 1.3 and 1.4, and the hours and days between cities

## Scripting

To open the Start menu from another tool, for example a hotkey app or Shortcuts:

```sh
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("local.Taskbar.toggleStartMenu", $(), $(), true)'
```

Starting Spacebar with `--check-for-updates` checks for updates as the menu item does, and `--install-update` also installs a newer version without asking. Both apply when Spacebar starts, not to a copy that's already running:

```sh
open /Applications/Spacebar.app --args --install-update
```

`--export-settings FILE` writes this Mac's shared settings to a file and exits, without starting the taskbar. `--import-settings FILE` applies a file's settings as Spacebar starts. `scripts/deploy.sh` uses both:

```sh
/Applications/Spacebar.app/Contents/MacOS/Spacebar --export-settings ~/Desktop/Spacebar.plist
open /Applications/Spacebar.app --args --import-settings ~/Desktop/Spacebar.plist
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
| `Widgets.swift` | The list of tray widgets, which are shown and in what order, plus pieces the flyouts share |
| `StartMenu.swift` | App catalog, search, and the Start menu |
| `Flyout.swift` | The shared popup window, the calendar and the volume flyout |
| `Preview.swift` | The hover list of windows and tabs, and browser tabs through AppleScript |
| `DesktopMover.swift` | Send to: carries windows to another desktop |
| `HomeFolder.swift` | The Home button, its folder and Finder's favourites |
| `Trash.swift` | The Trash button: opening, emptying and dropping files on it |
| `SharedSettings.swift` | Copying settings to and from a file, for another Mac |
| `SystemMonitor.swift` | System Monitor: CPU, memory, disk, GPU, network and the busiest processes, and the ring |
| `Weather.swift` | Weather: Open-Meteo's forecast and city search |
| `DesktopLauncher.swift` | The search box that opens an app on an empty desktop |
| `Calculator.swift` | The calculator: expression parser, history and keypad |
| `Stopwatch.swift` | Stopwatches and their history |
| `Todo.swift` | The to-do list |
| `Countdown.swift` | Timer & Pomodoro |
| `Clipboard.swift` | Clipboard History |
| `CopyNote.swift` | The note that shows what you copied |
| `Scanner.swift` | The Code Scanner: capturing the screen, an area or the clipboard, finding codes with Vision, and what each one means |
| `ScreenTime.swift` | Screen Time: counting, the session, and the day, week and year charts |
| `DeviceInfo.swift` | About This Mac |
| `Snake.swift` | Snake: the rules and the board |
| `Media.swift` | What's playing, and the media keys |
| `KeepAwake.swift` | Keep Awake, and the Dark Mode Switch |
| `WorldClock.swift` | The world clock under the calendar, and its search by city, country and time zone |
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
