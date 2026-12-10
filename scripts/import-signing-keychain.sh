#!/bin/bash
# Sets up Spacebar's signing certificate on this Mac from a copy of the signing
# keychain that make-signing-identity.sh made on another Mac. ./build.sh then
# signs exactly as that Mac does, so people keep their permissions and the
# in-app updater accepts the build. The release workflow on GitHub uses it too.
#
#   scripts/import-signing-keychain.sh path/to/taskbar-signing.keychain-db
#
# The keychain's password comes from SIGNING_KEYCHAIN_PASSWORD, or is asked for.
# On the Mac that made it, the keychain is ~/Library/Keychains/taskbar-signing.keychain-db
# and its password is in ~/Library/Application Support/Taskbar Signing/keychain-password.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Taskbar Local Signing"
KEYCHAIN="$HOME/Library/Keychains/taskbar-signing.keychain-db"
SECRETS="$HOME/Library/Application Support/Taskbar Signing"
PASSWORD_FILE="$SECRETS/keychain-password"
# The certificate every release is signed with: its SHA-1, from the requirement
# the in-app updater checks.
EXPECTED="$(sed -E 's/.*certificate leaf = H"([0-9a-fA-F]+)".*/\1/' scripts/signing-requirement.txt | tr a-f A-F)"

SOURCE="${1:-}"
if [[ -z "$SOURCE" || ! -f "$SOURCE" ]]; then
  echo "Usage: scripts/import-signing-keychain.sh path/to/taskbar-signing.keychain-db" >&2
  exit 1
fi

# The SHA-1 of the signing certificate in a keychain, or nothing.
certificate_in() {
  security find-certificate -c "$NAME" -Z "$1" 2>/dev/null | awk '/^SHA-1 hash:/ { print toupper($3) }'
}

if [[ -f "$KEYCHAIN" && -f "$PASSWORD_FILE" ]]; then
  if [[ "$(certificate_in "$KEYCHAIN")" == "$EXPECTED" ]]; then
    echo "Already set up: $KEYCHAIN"
    exit 0
  fi
  echo "✗ $KEYCHAIN holds a different certificate. Move it and" >&2
  echo "  $PASSWORD_FILE aside first." >&2
  exit 1
fi
if [[ -e "$KEYCHAIN" ]]; then
  echo "✗ $KEYCHAIN exists without its password file. Move it aside first." >&2
  exit 1
fi

PASSWORD="${SIGNING_KEYCHAIN_PASSWORD:-}"
if [[ -z "$PASSWORD" ]]; then
  read -r -s -p "The signing keychain's password: " PASSWORD
  echo
fi

umask 077
mkdir -p "$HOME/Library/Keychains" "$SECRETS"
cp "$SOURCE" "$KEYCHAIN"
fail() {
  rm -f "$KEYCHAIN" "$PASSWORD_FILE"
  echo "✗ $1" >&2
  exit 1
}
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN" 2>/dev/null || fail "That password doesn't open the keychain."
security set-keychain-settings "$KEYCHAIN"   # no automatic locking
[[ "$(certificate_in "$KEYCHAIN")" == "$EXPECTED" ]] || fail "That keychain doesn't hold Spacebar's certificate."
printf '%s' "$PASSWORD" > "$PASSWORD_FILE"
echo "✓ Set up $KEYCHAIN. ./build.sh now signs with Spacebar's certificate."
