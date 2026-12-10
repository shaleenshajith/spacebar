Spacebar
A Windows-style taskbar for macOS 14 (Sonoma) or later, on Apple silicon or Intel Macs.


INSTALL

1. Drag Spacebar into your Applications folder.

2. Open Spacebar from Applications. macOS says it can't verify the app,
   because Spacebar isn't from a developer registered with Apple.
   Click Done.

3. Open System Settings › Privacy & Security. Scroll down to the message
   about Spacebar and click Open Anyway, then confirm with your password.
   You only do this once.

   Or, in Terminal:  xattr -dr com.apple.quarantine /Applications/Spacebar.app

Spacebar then appears along the bottom of the screen, and a welcome
window shows the two permissions it needs.


PERMISSIONS

Spacebar asks for these the first time a feature needs them. Turn
Spacebar on in System Settings › Privacy & Security when asked. Settings ›
Permissions shows which are on.

- Accessibility: switching desktops, Send to, window lists, tabs in
  Finder and other apps, badges on the buttons, spotting apps that stop
  responding, the media buttons, and pasting from Clipboard History.
- Screen & System Audio Recording: window and tab titles. Spacebar reads
  the titles only and never records the screen. Takes effect once
  Spacebar restarts: choose Quit & Reopen when macOS asks.
- Automation: asked once per browser when you hover over it, to list its
  tabs, once for Finder when you click the Home button, and once for
  System Events when you use the dark mode switch.

Everything else works without permissions.


GOOD TO KNOW

- While Keep Windows Above the Taskbar is on (the default), Spacebar sets
  your Dock to the bottom, always shown, with small icons, so windows stay
  clear of the bar. Your own Dock settings are saved first and put back
  when you quit Spacebar, even by force quitting. They stay while you log
  out or restart, ready for next time.
- Right-click an empty part of the bar for Spacebar Settings, where you
  can add or remove tray widgets, plus Open at Login, Restart and Quit.
- Clipboard History and Screen Time stay on your Mac, in
  ~/Library/Application Support/Spacebar. Passwords copied from password
  managers are never kept.
- Spacebar updates itself. Once a day it asks GitHub whether there's a
  newer version, and offers to install it. Turn this off in Settings ›
  General, or check any time with Check for Updates in the bar's
  right-click menu. Updates don't ask you to confirm Open Anyway again.
- If something doesn't work, Spacebar's log at ~/Library/Logs/Spacebar.log
  may say why.


UNINSTALL

Open Spacebar Settings (right-click an empty part of the bar), then
General › Uninstall. Spacebar puts your Dock back, removes its settings
and data, and moves itself to the Trash.

Dragging Spacebar to the Trash while it runs also puts your Dock back.


The icons are from Lucide (lucide.dev). Their license is inside the app,
in Contents/Resources/Lucide-LICENSE.txt.
