#!/bin/bash
# Gives GitHub this Mac's signing keychain and its password, as the encrypted
# Actions secrets SIGNING_KEYCHAIN and SIGNING_KEYCHAIN_PASSWORD, so the release
# workflow signs Spacebar with the same certificate. Only workflows in the repo
# can read them, and GitHub never shows them again, even to you.
#
#   scripts/upload-signing-secrets.sh [owner/repo]
#
# Needs the GitHub CLI (gh), signed in to an account that can change the repo.
set -euo pipefail
cd "$(dirname "$0")/.."

KEYCHAIN="$HOME/Library/Keychains/taskbar-signing.keychain-db"
PASSWORD_FILE="$HOME/Library/Application Support/Taskbar Signing/keychain-password"
REPO="${1:-$(git remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')}"

if [[ ! -f "$KEYCHAIN" || ! -f "$PASSWORD_FILE" ]]; then
  echo "✗ There's no signing keychain on this Mac." >&2
  exit 1
fi
# The values go through stdin, never the command line or the screen.
base64 -i "$KEYCHAIN" | gh secret set SIGNING_KEYCHAIN --repo "$REPO"
gh secret set SIGNING_KEYCHAIN_PASSWORD --repo "$REPO" < "$PASSWORD_FILE"
echo "✓ $REPO can now sign releases."
