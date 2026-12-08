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

Spacebar then appears along the bottom of the screen.


PERMISSIONS

Spacebar asks for these the first time a feature needs them. Turn
Spacebar on in System Settings › Privacy & Security when asked.

- Accessibility: switching desktops, Send to, window lists, and tabs in
  Finder and other apps.
- Screen & System Audio Recording: window and tab titles. Spacebar reads
  the titles only and never records the screen. Takes effect once
  Spacebar restarts: choose Quit & Reopen when macOS asks.
- Automation: asked once per browser when you hover over it, to list its
  tabs, and once for Finder when you click the Home button.

Everything else works without permissions.


GOOD TO KNOW

- While Keep Windows Above the Taskbar is on (the default), Spacebar sets
  your Dock to the bottom, always shown, with small icons, so windows stay
  clear of the bar. Your own Dock settings are saved first and put back
  when you choose Quit Spacebar from its menu. If Spacebar is force quit,
  open it again and choose Quit Spacebar to get your Dock back.
- Right-click an empty part of the bar for settings, Open at Login,
  Restart and Quit.
- If something doesn't work, Spacebar's log at ~/Library/Logs/Spacebar.log
  may say why.


UNINSTALL

Right-click an empty part of the bar and choose Quit Spacebar, then move
Spacebar from Applications to the Trash.


The icons are from Lucide (lucide.dev). Their licence is inside the app,
in Contents/Resources/Lucide-LICENSE.txt.
