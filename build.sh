#!/bin/bash
# Builds build/Spacebar.app with swiftc. Needs only the Command Line Tools, not Xcode.
#   ./build.sh          build
#   ./build.sh run      build, then (re)start it from build/
#   ./build.sh install  build, copy it to /Applications, then (re)start it from there
#   ./build.sh dist     build for Apple silicon and Intel, then pack it for sharing in dist/
#   ./build.sh universal  build for Apple silicon and Intel, without packing (scripts/deploy.sh)
#   ./build.sh test     build and run the tests in Tests/
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Spacebar.app"
MIN_MACOS=14.0
FLAGS=(-swift-version 5 -O)
HOST_TARGET=(-target "$(uname -m)-apple-macos$MIN_MACOS")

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

if [[ "${1:-}" == test ]]; then
  # All of Spacebar's code plus the tests; TESTING leaves out the app's entry point.
  echo "▸ Compiling the tests"
  swiftc "${FLAGS[@]}" "${HOST_TARGET[@]}" -D TESTING -parse-as-library Sources/Taskbar/*.swift Tests/*.swift -o build/SpacebarTests
  echo "▸ Running the tests"
  exec build/SpacebarTests
fi

if [[ "${1:-}" == dist || "${1:-}" == universal ]]; then
  # One binary for both kinds of Mac.
  for arch in arm64 x86_64; do
    echo "▸ Compiling for $arch"
    swiftc "${FLAGS[@]}" -target "$arch-apple-macos$MIN_MACOS" -parse-as-library Sources/Taskbar/*.swift -o "build/Spacebar-$arch"
  done
  lipo -create build/Spacebar-arm64 build/Spacebar-x86_64 -output build/Spacebar
  rm build/Spacebar-arm64 build/Spacebar-x86_64
else
  echo "▸ Compiling"
  swiftc "${FLAGS[@]}" "${HOST_TARGET[@]}" -parse-as-library Sources/Taskbar/*.swift -o build/Spacebar
fi

if [[ ! -f build/AppIcon.icns ]]; then
  echo "▸ Drawing the icon"
  swiftc "${FLAGS[@]}" "${HOST_TARGET[@]}" scripts/make-icon.swift -o build/make-icon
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
# Each gets a "clean exit" note first, so its Dock watcher (see CleanExit in
# DockReserve.swift) leaves the Dock tucked away for the copy that starts next.
stop_spacebar() {
  local stopped=1 name pid
  local notes="$HOME/Library/Application Support/Spacebar/Running"
  mkdir -p "$notes"
  for pid in $(pgrep -f "/(Spacebar|Taskbar|Probar)\.app/Contents/MacOS/(Spacebar|Taskbar|Probar)( |$)" || true); do
    touch "$notes/clean-exit-$pid"
  done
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
  dist)
    # The app and a read-me, as a disk image (with an Applications shortcut to
    # drag onto) and as a zip, named by the version in Resources/Info.plist.
    version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
    name="Spacebar-$version"
    stage="build/dist/$name"
    rm -rf build/dist "dist/$name.dmg" "dist/$name.zip"
    mkdir -p "$stage" dist
    cp -R "$APP" "$stage/"
    cp Resources/ReadMeFirst.txt "$stage/Read Me First.txt"

    echo "▸ Zipping"
    # No resource forks or extended attributes: they'd unzip as "._" files.
    ditto -c -k --norsrc --noextattr --keepParent "$stage" "dist/$name.zip"

    echo "▸ Making the disk image"
    ln -s /Applications "$stage/Applications"
    hdiutil create -quiet -volname "Spacebar $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "dist/$name.dmg"
    rm -rf build/dist

    (cd dist && shasum -a 256 "$name.dmg" "$name.zip" > "$name.sha256")
    echo "✓ Packed dist/$name.dmg and dist/$name.zip ($(lipo -archs "$APP/Contents/MacOS/Spacebar"))"
    ;;
esac
