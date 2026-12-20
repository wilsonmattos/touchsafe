#!/bin/bash
# Tests the Mac app without putting a window on the screen, and draws its windows into files.
#   bash Mac/test.sh                     every test
#   bash Mac/test.sh T-162               the tests with that number; fails when there are none
#   bash Mac/test.sh pictures <folder>   every screen, light and dark
# Only invented cards. No vault, Keychain, iCloud or clipboard of this Mac is touched, and nobody is asked for a finger.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/touchsafe-mac.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
shared=(); while IFS= read -r f; do shared+=("$f"); done < Mac/shared.txt
mac=(); for f in Mac/*.swift; do case "$f" in Mac/TouchSafeMac.swift|Mac/Live.swift) ;; *) mac+=("$f") ;; esac; done
xcrun -sdk macosx swiftc -swift-version 5 -parse-as-library -disable-sandbox -D DEBUG -D TESTING -target "$(uname -m)-apple-macos15.0" \
    Core/*.swift "${shared[@]}" "${mac[@]}" Tests/Support.swift Tests/Mac/*.swift -o "$work/touchsafe-mac-check"
CFFIXED_USER_HOME="$work/home" "$work/touchsafe-mac-check" "$@"
