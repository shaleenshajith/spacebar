#!/bin/bash
# Prints the notes for a release: its section of CHANGELOG.md, then a line of
# "---" and how to install Spacebar for the first time. The in-app updater
# shows only what comes before the "---".
#
#   scripts/release-notes.sh 1.2
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?Usage: scripts/release-notes.sh VERSION}"
NOTES="$(awk -v heading="## $VERSION" '
  $0 == heading { found = 1; next }
  found && /^## / { exit }
  found { print }
' CHANGELOG.md | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}')"

if [[ -z "$NOTES" ]]; then
  echo "✗ CHANGELOG.md has no \"## $VERSION\" section." >&2
  exit 1
fi
if grep -qx -- '---' <<< "$NOTES"; then
  echo "✗ The notes for $VERSION can't contain a line of \"---\"." >&2
  exit 1
fi

cat <<EOF
$NOTES

---

**New to Spacebar?** Download Spacebar-$VERSION.dmg below, open it and drag Spacebar into Applications. The first time you open it, macOS asks you to confirm under System Settings › Privacy & Security › Open Anyway, because Spacebar isn't registered with Apple. After that, Spacebar updates itself.
EOF
