#!/bin/bash
# Called by Mac/archive.sh with a built, signed app. Makes the disk image, has Apple notarize the app
# and the image, and staples both, so they open without a connection.
#   bash Design/dmg.sh <TouchSafe.app> <signer> <folder for the image>
# signer is the certificate's fingerprint. The App Store Connect API key is the one that signing/upload.txt
# names; the first lines of iOS/archive.sh explain that file (TOUCHSAFE_UPLOAD names another one).
#
# The window that says where to drag the app is set up by the Finder, which opens it on the screen for a
# moment and may ask once for permission. While the screen is locked, or with TOUCHSAFE_PLAIN=1, that is
# left out: the image then shows the app and the Applications folder in a plain window.
set -euo pipefail
umask 077
# Only the tools that come with macOS. Others with the same names can differ.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[ $# = 3 ] || { sed -n '4s/^# *//p' "$0" >&2; exit 2; }
app="$1"; signer="$2"; folder="$3"
root="$(cd "$(dirname "$0")/.." && pwd)"
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
fail() { echo "FAILED $1" >&2; exit 1; }
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
out="$folder/TouchSafe-$version.dmg"
work="$(mktemp -d "${TMPDIR:-/tmp}/touchsafe-dmg.XXXXXXXX")"
mount=""
trap '[ -z "$mount" ] || hdiutil detach "$mount" -quiet -force || true; rm -rf "$work"' EXIT

# Writes the key where only this script and notarytool read it. Never to the screen and never into a
# command, where other programs could see it. It is gone when the script ends.
upload="${TOUCHSAFE_UPLOAD:-$root/signing/upload.txt}"
setting() { sed -n "s/^$1  *//p" "$upload" 2>/dev/null | head -1 | tr -d '[:space:]' || true; }
service="$(setting service)"; key="$(setting key)"; issuer="$(setting issuer)"
[ -n "$service" ] && [ -n "$key" ] && [ -n "$issuer" ] || fail "$upload must name the Keychain entry of the API key (service), its key ID (key) and the issuer ID (issuer)."
mkdir "$work/login"
{
    echo "-----BEGIN PRIVATE"" KEY-----"
    security find-generic-password -s "$service" -a "$key" -w 2>/dev/null | fold -w 64
    echo
    echo "-----END PRIVATE"" KEY-----"
} | grep . > "$work/login/key.p8" || true
openssl pkey -in "$work/login/key.p8" -noout > /dev/null 2>&1 || fail "the Keychain has no usable key for the entry that $upload names."
# notarytool exits 0 even when Apple rejects a file, so the answer is read. No endless wait for Apple.
notarize() {
    xcrun notarytool submit "$1" --key "$work/login/key.p8" --key-id "$key" --issuer "$issuer" --wait --timeout 45m | tee "$work/notary.txt"
    grep -q 'status: Accepted' "$work/notary.txt" || fail "Apple did not accept $(basename "$1"). See: xcrun notarytool log <id>"
}

mkdir -p "$work/files"
ditto "$app" "$work/files/TouchSafe.app"
app="$work/files/TouchSafe.app"
ditto -c -k --keepParent "$app" "$work/app.zip"
notarize "$work/app.zip"
xcrun stapler staple "$app"

ln -s /Applications "$work/files/Applications"
locked() { ioreg -n Root -d1 -a | plutil -extract IOConsoleLocked raw - 2>/dev/null | grep -q true; }
plain="${TOUCHSAFE_PLAIN:-}"
if [ -z "$plain" ] && locked; then echo "The screen is locked, so the image gets a plain window."; plain=1; fi
if [ -z "$plain" ]; then
    mkdir "$work/files/.background"
    xcrun swift "$root/Design/dmg-background.swift" "$work/files/.background/background.tiff"
fi
chmod -R go+rX "$work/files"
hdiutil create -quiet -volname TouchSafe -srcfolder "$work/files" -fs HFS+ -format UDRW "$work/rw.dmg"
if [ -z "$plain" ]; then
    mount="$(hdiutil attach "$work/rw.dmg" -readwrite -noverify -noautoopen | sed -n 's/.*\(\/Volumes\/.*\)$/\1/p' | head -1)"
    # The Finder can take a moment to notice a new disk.
    for _ in $(seq 1 20); do
        [ "$(osascript -e 'on run argv' -e 'tell application "Finder" to exists disk (item 1 of argv)' -e 'end run' "$(basename "$mount")" 2>/dev/null)" = true ] && break
        sleep 0.5
    done
    osascript - "$(basename "$mount")" <<'A' || echo "The Finder did not set up the window. The image is complete without it."
on run argv
  with timeout of 60 seconds
    tell application "Finder"
      tell disk (item 1 of argv)
        open
        set w to container window
        set current view of w to icon view
        set toolbar visible of w to false
        set statusbar visible of w to false
        set bounds of w to {300, 200, 900, 600}
        set o to icon view options of w
        set arrangement of o to not arranged
        set icon size of o to 128
        set text size of o to 13
        set background picture of o to file ".background:background.tiff"
        set position of item "TouchSafe.app" to {150, 190}
        set position of item "Applications" to {450, 190}
        -- People who show hidden files would otherwise see these over the artwork.
        repeat with hiddenName in {".background", ".fseventsd", ".DS_Store", ".Trashes"}
          try
            set position of item (hiddenName as text) to {300, 1200}
          end try
        end repeat
        update without registering applications
        delay 1
        close
      end tell
    end tell
  end timeout
end run
A
    sync
    hdiutil detach "$mount" -quiet; mount=""
fi
mkdir -p "$folder"
hdiutil convert "$work/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$work/TouchSafe-$version.dmg"
codesign --force --sign "$signer" --timestamp "$work/TouchSafe-$version.dmg"
notarize "$work/TouchSafe-$version.dmg"
xcrun stapler staple "$work/TouchSafe-$version.dmg"
spctl --assess --type open --context context:primary-signature --verbose "$work/TouchSafe-$version.dmg"
mv "$work/TouchSafe-$version.dmg" "$out"
echo "Created $out"
