#!/bin/bash
# Installs or updates Spacebar on other Macs over SSH, built from this folder.
#
#   scripts/deploy.sh pro-mac-1 pro-mac-2           install or update
#   scripts/deploy.sh --my-settings pro-mac-1       ...and give them this Mac's settings
#   scripts/deploy.sh --settings FILE pro-mac-1     ...and the settings in FILE
#                                                   (Settings › General › Export…)
#
# Each Mac is a host ssh knows (say from ~/.ssh/config) and can log in to with
# a key, as the person who uses that Mac. On each one it checks that the copy is
# signed with Spacebar's certificate, quits the running Spacebar (leaving the
# Dock as it is), swaps in the new one and starts it. A first install also turns
# on Open at Login.
#
# Settings are what's on the bar and how it behaves (pinned apps, widgets, the
# Home folder, the Home key), never to-dos, stopwatches or the clipboard.
# Updates keep their permissions. After a first install, someone at that Mac
# has to allow Accessibility and Screen Recording: Spacebar's welcome window
# lists them.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "✗ $1" >&2; exit 1; }
usage() { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 1; }

settings=""
my_settings=0
hosts=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --my-settings) my_settings=1; shift ;;
    --settings) [[ $# -ge 2 ]] || usage; settings="$2"; shift 2 ;;
    -h|--help) usage ;;
    -*) echo "Unknown option $1" >&2; usage ;;
    *) hosts+=("$1"); shift ;;
  esac
done
[[ ${#hosts[@]} -gt 0 ]] || usage
[[ -z "$settings" || -f "$settings" ]] || fail "There's no settings file at $settings."
[[ -z "$settings" || $my_settings == 0 ]] || fail "Use --settings or --my-settings, not both."

echo "▸ Building for Apple silicon and Intel"
./build.sh universal > build/deploy-build.log 2>&1 || { cat build/deploy-build.log >&2; fail "The build failed."; }
APP=build/Spacebar.app
codesign --verify --deep --strict -R scripts/signing-requirement.txt "$APP" 2>/dev/null \
  || fail "$APP isn't signed with Spacebar's certificate, so other Macs would lose its permissions and updates. Set up signing first (see README)."
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
from="$(git log -1 --format=%h 2>/dev/null || echo "?")"
[[ -z "$(git status --porcelain 2>/dev/null)" ]] || from="$from plus uncommitted changes"
echo "  Spacebar $version, from $from"

stage=build/deploy
rm -rf "$stage"
mkdir -p "$stage"
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$stage/Spacebar.zip"
cp scripts/signing-requirement.txt "$stage/"
if [[ $my_settings == 1 ]]; then
  "$APP/Contents/MacOS/Spacebar" --export-settings "$PWD/$stage/settings.plist" > /dev/null
  echo "  with this Mac's settings"
elif [[ -n "$settings" ]]; then
  cp "$settings" "$stage/settings.plist"
  echo "  with the settings in $settings"
fi

# Runs on each Mac, from the files copied to ~/Library/Caches/SpacebarDeploy.
read -r -d '' REMOTE <<'EOF' || true
set -euo pipefail
dir="$HOME/Library/Caches/SpacebarDeploy"
installed=/Applications/Spacebar.app
executable="$installed/Contents/MacOS/Spacebar"
cd "$dir"

rm -rf stage && mkdir stage
ditto -x -k Spacebar.zip stage
codesign --verify --deep --strict -R signing-requirement.txt stage/Spacebar.app 2>/dev/null \
  || { echo "✗ The copy there isn't signed with Spacebar's certificate. Not installing it."; exit 1; }
new="$(defaults read "$dir/stage/Spacebar.app/Contents/Info.plist" CFBundleShortVersionString)"

old=""
if [[ -d "$installed" ]]; then
  [[ "$(defaults read "$installed/Contents/Info.plist" CFBundleIdentifier 2>/dev/null)" == local.Taskbar ]] \
    || { echo "✗ $installed there is a different app. Not replacing it."; exit 1; }
  old="$(defaults read "$installed/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "?")"
fi
[[ -w /Applications ]] || { echo "✗ $(whoami) can't write to /Applications there."; exit 1; }

# Quit the running copy. The clean-exit note tells its Dock watcher (see
# CleanExit in DockReserve.swift) to leave the Dock for the copy that starts next.
notes="$HOME/Library/Application Support/Spacebar/Running"
mkdir -p "$notes"
for pid in $(pgrep -f "/(Spacebar|Taskbar|Probar)\.app/Contents/MacOS/(Spacebar|Taskbar|Probar)( |$)" || true); do
  touch "$notes/clean-exit-$pid"
done
pkill -f "^$executable( |$)" 2>/dev/null || true
for _ in $(seq 50); do pgrep -f "^$executable( |$)" > /dev/null || break; sleep 0.1; done

rm -rf "$installed"
mv stage/Spacebar.app "$installed"

args=()
[[ -z "$old" ]] && args+=(--open-at-login)
[[ -f settings.plist ]] && args+=(--import-settings "$dir/settings.plist")
if [[ ${#args[@]} -gt 0 ]]; then open -g "$installed" --args "${args[@]}"; else open -g "$installed"; fi

running=""
for _ in $(seq 100); do
  running="$(pgrep -f "^$executable( |$)" | head -1 || true)"
  [[ -n "$running" ]] && break
  sleep 0.1
done
sleep 2   # it reads the settings file as it starts
cd / && rm -rf "$dir"

if [[ -z "$running" ]]; then
  echo "✗ Spacebar $new is installed but didn't start. Is $(whoami) logged in at that Mac?"
  exit 1
fi
if [[ -z "$old" ]]; then
  echo "✓ Installed Spacebar $new. Someone at this Mac needs to allow Accessibility and Screen Recording."
else
  echo "✓ Spacebar $old → $new"
fi
EOF

failed=()
for host in "${hosts[@]}"; do
  echo "▸ $host"
  if ssh -o BatchMode=yes -o ConnectTimeout=10 "$host" 'rm -rf ~/Library/Caches/SpacebarDeploy && mkdir -p ~/Library/Caches/SpacebarDeploy' \
     && scp -q -o BatchMode=yes "$stage"/* "$host:Library/Caches/SpacebarDeploy/" \
     && ssh -o BatchMode=yes "$host" 'bash -s' <<< "$REMOTE" | sed 's/^/  /'; then
    :
  else
    echo "  ✗ Couldn't update $host" >&2
    failed+=("$host")
  fi
done
rm -rf "$stage"

if [[ ${#failed[@]} -gt 0 ]]; then
  fail "Not updated: ${failed[*]}"
fi
echo "✓ Done"
