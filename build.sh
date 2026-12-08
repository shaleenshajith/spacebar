#!/bin/bash
# Builds build/Taskbar.app with swiftc. Needs only the Command Line Tools, not Xcode.
#   ./build.sh          build
#   ./build.sh run      build, then (re)start it from build/
#   ./build.sh install  build, copy it to /Applications, then (re)start it from there
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Spacebar.app"
FLAGS=(-swift-version 5 -O -target "$(uname -m)-apple-macos14.0")

# Some Command Line Tools installs keep a stale module map from an older version,
# and every Swift build then fails with "redefinition of module 'SwiftBridging'".
# Hide that file from the compiler with an overlay instead of changing system files.
CLT_SWIFT_INCLUDE=/Library/Developer/CommandLineTools/usr/include/swift
if [[ -f "$CLT_SWIFT_INCLUDE/module.modulemap" && -f "$CLT_SWIFT_INCLUDE/bridging.modulemap" ]]; then
  mkdir -p build/vfs
  : > build/vfs/empty.modulemap
  cat > build/vfs/overlay.yaml <<EOF
{
  "version": 0,
  "case-sensitive": "false",
  "roots": [{
    "type": "directory",
    "name": "$CLT_SWIFT_INCLUDE",
    "contents": [{ "type": "file", "name": "module.modulemap", "external-contents": "$PWD/build/vfs/empty.modulemap" }]
  }]
}
EOF
  # Both levels: Clang's, and Swift's own (used when it rebuilds SDK modules such as CoreMIDI).
  FLAGS+=(-vfsoverlay "$PWD/build/vfs/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$PWD/build/vfs/overlay.yaml")
fi

mkdir -p build

echo "▸ Compiling"
swiftc "${FLAGS[@]}" -parse-as-library Sources/Taskbar/*.swift -o build/Spacebar

if [[ ! -f build/AppIcon.icns ]]; then
  echo "▸ Drawing the icon"
  swiftc "${FLAGS[@]}" scripts/make-icon.swift -o build/make-icon
  rm -rf build/AppIcon.iconset
  build/make-icon build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

echo "▸ Packaging $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/Spacebar "$APP/Contents/MacOS/Spacebar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/Lucide-LICENSE.txt "$APP/Contents/Resources/Lucide-LICENSE.txt"   # the widget icons' licence

# Sign with the certificate from scripts/make-signing-identity.sh, so macOS keeps
# Taskbar's permissions across rebuilds. Without it, sign ad hoc.
SIGN_KEYCHAIN="$HOME/Library/Keychains/taskbar-signing.keychain-db"
SIGN_PASSWORD_FILE="$HOME/Library/Application Support/Taskbar Signing/keychain-password"
if [[ -f "$SIGN_KEYCHAIN" && -f "$SIGN_PASSWORD_FILE" ]]; then
  security unlock-keychain -p "$(cat "$SIGN_PASSWORD_FILE")" "$SIGN_KEYCHAIN"
  # codesign only looks in the keychain search list, so the signing keychain joins
  # the list just while signing, then the list is put back as it was.
  SEARCH_LIST=()
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"; line="${line%\"}"; line="${line#\"}"
    [[ -n "$line" && "$line" != "$SIGN_KEYCHAIN" ]] && SEARCH_LIST+=("$line")
  done < <(security list-keychains -d user)
  restore_search_list() { security list-keychains -d user -s ${SEARCH_LIST[@]+"${SEARCH_LIST[@]}"}; }
  trap restore_search_list EXIT
  security list-keychains -d user -s ${SEARCH_LIST[@]+"${SEARCH_LIST[@]}"} "$SIGN_KEYCHAIN"
  codesign --force --sign "Taskbar Local Signing" "$APP"
  restore_search_list
  trap - EXIT
else
  echo "  (signing ad hoc: run scripts/make-signing-identity.sh once to keep permissions across rebuilds)"
  codesign --force --sign - "$APP"
fi

echo "✓ Built $APP"

INSTALLED=/Applications/Spacebar.app
# Spacebar's earlier names, and their executables.
OLD_NAMES=(Taskbar Probar)

# Quits this project's copies only (under any of its names), not other apps.
stop_spacebar() {
  local stopped=1 name
  for name in Spacebar "${OLD_NAMES[@]}"; do
    pkill -f "^$PWD/build/$name.app/Contents/MacOS/$name" 2>/dev/null && stopped=0
    pkill -f "^/Applications/$name.app/Contents/MacOS/$name" 2>/dev/null && stopped=0
  done
  if [[ $stopped == 0 ]]; then sleep 0.5; fi
}

# Whether an app is this project's (its bundle ID stayed local.Taskbar).
ours() { [[ "$(defaults read "$1/Contents/Info.plist" CFBundleIdentifier 2>/dev/null)" == "local.Taskbar" ]]; }

case "${1:-}" in
  run)
    stop_spacebar
    open -g "$APP"    # -g: start in the background, keep focus where it is
    ;;
  install)
    if [[ -d "$INSTALLED" ]] && ! ours "$INSTALLED"; then
      echo "✗ $INSTALLED is a different app. Not replacing it." >&2
      exit 1
    fi
    stop_spacebar
    rm -rf "$INSTALLED"
    cp -R "$APP" "$INSTALLED"
    args=()
    # Installed before under an earlier name: remove that copy, and point Open at Login here.
    for name in "${OLD_NAMES[@]}"; do
      old="/Applications/$name.app"
      if [[ -d "$old" ]] && ours "$old"; then
        rm -rf "$old"
        echo "  (removed the old $old)"
        args=(--args --open-at-login)
      fi
    done
    open -g "$INSTALLED" ${args[@]+"${args[@]}"}
    echo "✓ Installed $INSTALLED"
    ;;
esac
