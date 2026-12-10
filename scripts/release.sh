#!/bin/bash
# Publishes the version in Resources/Info.plist for everyone: tags the pushed
# commit vX and pushes the tag. GitHub then tests, builds, signs and publishes
# the release (.github/workflows/release.yml), and copies of Spacebar offer it
# within a day.
#
#   scripts/release.sh
#
# Before running it:
#   1. Raise CFBundleShortVersionString in Resources/Info.plist, and CFBundleVersion by one.
#   2. Add a "## X" section to the top of CHANGELOG.md saying what's new.
#   3. Commit and push.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "✗ $1" >&2; exit 1; }

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
tag="v$version"
repo="$(git remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')"

scripts/release-notes.sh "$version" > /dev/null || fail "Add a \"## $version\" section to CHANGELOG.md first."
[[ -z "$(git status --porcelain)" ]] || fail "Commit your changes first."
[[ "$(git rev-parse --abbrev-ref HEAD)" == main ]] || fail "Releases come from main."
git fetch --quiet --tags origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "Push main first (or pull, if GitHub has newer commits)."
if git rev-parse --quiet --verify "refs/tags/$tag" > /dev/null; then
  fail "$tag is already released. Raise the version in Resources/Info.plist."
fi
latest="$(git tag --list 'v*' --sort=-version:refname | head -1)"
if [[ -n "$latest" && "$(printf '%s\n%s\n' "$latest" "$tag" | sort -V | tail -1)" != "$tag" ]]; then
  fail "$tag isn't newer than $latest."
fi

echo "Spacebar $version, from $(git log -1 --format='%h %s')"
if [[ -t 0 ]]; then
  read -r -p "Publish it for everyone? [y/N] " answer
  [[ "$answer" == [yY]* ]] || exit 1
fi

git tag -a "$tag" -m "Spacebar $version"
git push --quiet origin "$tag"
echo "✓ Tagged $tag. GitHub is building it: https://github.com/$repo/actions"
