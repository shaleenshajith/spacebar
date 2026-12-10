#!/bin/bash
# Creates a self-signed code-signing certificate for Taskbar, in a keychain of its own.
#
# Why: macOS remembers permissions such as Accessibility and Screen Recording by
# the app's signature. A build signed "ad hoc" gets a new signature every time, so
# those permissions stopped working after each rebuild. Signing every build with
# the same certificate keeps them.
#
# The keychain is separate from your login keychain, so signing never asks for
# your password, and it's left out of the keychain search list so other apps
# never see it. Its password is kept in a file only you can read.
#
# Run once; build.sh picks it up automatically. Running it again does nothing.
#
# Spacebar's releases are all signed with one certificate, made here once. On
# another Mac, copy that one over with import-signing-keychain.sh instead: a
# new certificate signs builds that the in-app updater won't install, and that
# need their permissions granted again.
set -euo pipefail

NAME="Taskbar Local Signing"
KEYCHAIN="$HOME/Library/Keychains/taskbar-signing.keychain-db"
SECRETS="$HOME/Library/Application Support/Taskbar Signing"
PASSWORD_FILE="$SECRETS/keychain-password"
OPENSSL=/usr/bin/openssl   # macOS's LibreSSL: its .p12 files import cleanly

if [[ -f "$KEYCHAIN" && -f "$PASSWORD_FILE" ]]; then
  echo "Already set up: $KEYCHAIN"
  exit 0
fi

if [[ -t 0 ]]; then
  echo "This makes a new signing certificate. If Spacebar's certificate already"
  echo "exists on another Mac or on GitHub, use scripts/import-signing-keychain.sh"
  read -r -p "instead. Make a new one? [y/N] " answer
  [[ "$answer" == [yY]* ]] || exit 1
fi

# A keychain whose password file is gone can't be unlocked again: move it aside
# (not deleted) and make a new one. The new certificate means granting
# Taskbar's permissions once more.
if [[ -f "$KEYCHAIN" ]]; then
  ASIDE="${KEYCHAIN%.keychain-db}.orphaned-$(date +%Y%m%d-%H%M%S).keychain-db"
  mv "$KEYCHAIN" "$ASIDE"
  echo "Password file missing: moved the old keychain to $ASIDE"
fi

umask 077
mkdir -p "$SECRETS"
PASSWORD="$("$OPENSSL" rand -hex 24)"
printf '%s' "$PASSWORD" > "$PASSWORD_FILE"

WORK="$(mktemp -d)"
cleanup() {
  rm -f "$WORK/cert.cnf" "$WORK/key.pem" "$WORK/cert.pem" "$WORK/identity.p12"
  rmdir "$WORK"
}
trap cleanup EXIT

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

echo "▸ Creating the certificate (valid for 10 years)"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
"$OPENSSL" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout pass:"$PASSWORD"

echo "▸ Storing it in $KEYCHAIN"
# create-keychain adds the new keychain to the search list; put the list back as it was.
ORIGINAL_SEARCH_LIST=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%\"}"; line="${line#\"}"
  [[ -n "$line" ]] && ORIGINAL_SEARCH_LIST+=("$line")
done < <(security list-keychains -d user)

security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security list-keychains -d user -s "${ORIGINAL_SEARCH_LIST[@]}"
security set-keychain-settings "$KEYCHAIN"          # no automatic locking
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign >/dev/null
# Lets codesign use the key without a dialog.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null

echo "✓ Created the signing identity \"$NAME\""
