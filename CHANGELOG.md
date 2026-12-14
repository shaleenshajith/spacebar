# Changes

Each version's section becomes its release notes on GitHub, and what Spacebar shows when it offers the update.

## 1.4

- A new copy of Spacebar starts with just the To Do and Volume widgets in the tray. Turn the others on in Settings › Widgets. If you've already chosen your widgets, nothing changes.
- A Force Quit widget lists the open apps, with any that aren't responding first, each with a Force Quit button. Force Quit Applications… opens macOS's own window.
- Start lists apps one folder deeper, such as Creative Cloud in Applications › Utilities › Adobe Creative Cloud › ACC. Helpers that never show a window are left out.
- Menu bar apps such as Tailscale no longer keep a button after their window closes.
- Right-click an app in Start and choose Hide from Start to leave it out, say an uninstaller. Settings › General brings hidden apps back.
- Drop files on an app's button to open them with that app, or hold them there to bring the app forward. Drop files on the Trash button to move them to the Trash, or a disk to eject it.
- A System Monitor widget: a ring in the tray whose four quarters show CPU, memory, disk and GPU, green to red. Rest the pointer on it for the figures, network speed and the busiest apps; click to keep them open.
- Every widget, and the clock's calendar, opens when you rest the pointer on it and closes when you move away. Click it to keep it open; click again or press Esc to close it. Pins last only while the flyout is open.
- Rest the pointer on Home for your Finder favourites, without right-clicking. Clicking Home still opens the home folder.
- Rest the pointer on the Start button to open the Start menu, and move away to close it. Click the button, press Home or ⌃⎋, or click into the menu to keep it open and type.
- The Start, Home and Trash buttons are evenly spaced.
- When you copy something, a small note in the bottom-right corner shows what, for ten seconds or until you paste. Passwords never show. Turn it off in Settings › General.
- A Code Scanner widget reads every QR code and barcode on the screen, in an area you drag over, or in a copied picture. Each is numbered on a small copy of the picture and says what it is, such as a link, a Wi-Fi network or a contact, with buttons to open or copy it, or to copy a Wi-Fi password. Codes are read on this Mac and nothing is kept.
- Something copied in Spacebar's own flyouts says "Copied from Spacebar" in the copy note, not the app behind it.
- An arrow at the start of the tray shows the widgets you've turned off, as in Windows. Choose one to open it, or right-click it to put it back in the tray.
- The Screen Time widget shows how long you've been at the Mac this session. Its flyout has Day, Week and Year, with daily averages, and screen time is now kept for two years instead of five weeks.
- Drag a widget along the tray to move it, or right-click it to move it left or right or remove it. Settings › Widgets has Reset Order.
- A Weather widget shows the temperature in the tray. Rest the pointer on it for the next hours and days; click to keep the forecast open. Forecasts are from Open-Meteo.
- Adding a world clock is easier. The + under the calendar swaps the month for a search that finds any city or town, such as Thrissur, as well as countries and time zones, such as India or IST. Each match shows its time now; choose one with the arrow keys and Return, or click it. A slip in the spelling still finds it.
- The Weather widget's city search also forgives a slip in the spelling.
- Copy your settings to another Mac with Export… and Import… in Settings › General. scripts/deploy.sh installs or updates Spacebar on other Macs over SSH.

## 1.3

- A Trash button next to Home. Click it to open the Trash on the desktop you're on, or right-click it to empty the Trash.
- Right-click the Home button to see the folders pinned in Finder's sidebar, and open one in a new Finder window.

## 1.2

- Spacebar now updates itself. Once a day it asks GitHub whether there's a newer version and, if there is, shows what's new and offers to install it. Turn this off in Settings › General.
- Check for Updates… is in the taskbar's right-click menu and in Settings.
- Updates are installed only if they're signed with Spacebar's own certificate, so your permissions carry over.

## 1.1

- New tray widgets, each of which you can switch on or off in Settings › Widgets: clipboard history, keep awake, a countdown timer and Pomodoro, media controls, Snake, a dark and light switch, screen time, and About This Mac.
- The calendar shows a world clock, and has a time calculator for things like "9 am to 5:30 pm".
- App buttons show the same badges as the Dock, and glow when an app wants your attention.
- Apps that stop responding turn grey, with a red ✕ to force quit them.
- Settings, About and Welcome windows, and VoiceOver labels.
- Your Dock settings come back even if Spacebar crashes, is force quit or is moved to the Trash. Uninstall Spacebar from Settings.

## 1.0

- The first version: apps grouped by desktop, tab and window previews, a Start menu, and tray widgets for to-dos, stopwatches, a calculator and volume.
