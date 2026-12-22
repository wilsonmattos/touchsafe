#!/bin/bash
# Makes the Mac app and its disk image from the last commit, with the same version as the iPhone app.
#   bash Mac/archive.sh [--replace]         signed and notarized, in dist/mac/<version>; installs nothing
#   bash Mac/archive.sh unsigned            builds the files as they are, without signing; keeps nothing
#   bash Mac/archive.sh check <version>     looks at a finished image again
#   bash Mac/archive.sh install <version>   puts that app into /Applications
#   bash Mac/archive.sh version             says the version, the next build number and the commit
# The version is the one in the Xcode project, such as 1.5.0, and names the disk image, TouchSafe-1.5.0.dmg.
# The app inside carries the build number, the day and a serial such as 2026121902, see number.sh: the same
# as the iPhone app of the same commit. An image of a version that exists is made again only with --replace.
#
# The signed build needs four things. signing/ is not in git.
#   a Developer ID Application certificate with its private key, in the Keychain
#   signing/TouchSafe.provisionprofile      made with it, for iCloud (TOUCHSAFE_MAC_PROFILE names another file)
#   signing/upload.txt                      the key for notarization, see Design/dmg.sh
#   signing/updates.txt                     the update key, see Design/updates.sh (TOUCHSAFE_UPDATE_KEY names another file)
# It sends the app to Apple to be notarized, which publishes nothing. Only the signed build has the updater:
# it embeds Sparkle, and beside the disk image it leaves appcast.xml, which goes with it into the release.
# An unsigned build has no part of it, as a copy built from source.
set -euo pipefail
umask 077
# Only the tools that come with macOS.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
team=J946N9KNJQ
id=com.rapidcrush.touchsafe
profile="${TOUCHSAFE_MAC_PROFILE:-signing/TouchSafe.provisionprofile}"
updates="${TOUCHSAFE_UPDATE_KEY:-signing/updates.txt}"
sparkle=@rpath/Sparkle.framework/Versions/B/Sparkle        # the one library that does not come with macOS, in a signed build
builds=dist/mac
work="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/touchsafe-mac.XXXXXXXX")" && pwd -P)"
mount=""
trap '[ -z "$mount" ] || hdiutil detach "$mount" -quiet -force || true; rm -rf "$work"' EXIT
fail() { echo "FAILED $1" >&2; exit 1; }
usage() { sed -n '3,7s/^# \{0,1\}//p' Mac/archive.sh >&2; exit 2; }
value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }      # nothing when it is missing
. ./number.sh

# Sets $version, from the project as it is (a signed build has committed it), and $commit.
name_version() {
    commit="$(git rev-parse HEAD)"
    version="$(project_version)"
}

# build <folder with the sources> [<folder with Sparkle>]: sets $app. With Sparkle, the app gets the updater.
build() {
    local tree="$1" arch shared=() f jobs=() job extra=() name
    app="$work/TouchSafe.app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    while IFS= read -r f; do shared+=("$f"); done < "$tree/Mac/shared.txt"
    if [ -n "${2:-}" ]; then extra=(-D UPDATER -F "$2" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks); fi
    echo "Building $version ($build) for Apple silicon and Intel…"
    # From inside the folder, so that no folder name of this Mac gets into the app.
    for arch in arm64 x86_64; do
        ( cd "$tree" && xcrun -sdk macosx swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization -gnone -disable-sandbox -module-name TouchSafe \
            -target "$arch-apple-macos15.0" ${extra[@]+"${extra[@]}"} Core/*.swift "${shared[@]}" Mac/*.swift -o "$work/TouchSafe-$arch" ) > "$work/$arch.log" 2>&1 &
        jobs+=("$!")
    done
    for job in "${jobs[@]}"; do wait "$job" || { grep -h -E 'error' "$work"/*.log | sort -u | head -20 >&2; fail "the Mac app does not build."; }; done
    lipo -create "$work/TouchSafe-arm64" "$work/TouchSafe-x86_64" -output "$app/Contents/MacOS/TouchSafe"
    chmod 755 "$app/Contents/MacOS/TouchSafe"
    cp "$tree/Mac/TouchSafe.icns" "$tree/App/PrivacyInfo.xcprivacy" "$app/Contents/Resources/"
    cp "$tree/Mac/Info.plist" "$app/Contents/Info.plist"
    plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$build" "$app/Contents/Info.plist"
    plutil -replace TouchSafeCommit -string "${commit:0:7}" "$app/Contents/Info.plist"
    if [ -z "${2:-}" ]; then
        # Nothing, and no other program, should offer a released update for this copy.
        for name in $(/usr/libexec/PlistBuddy -c Print "$app/Contents/Info.plist" | sed -n 's/^ *\(SU[A-Za-z]*\) = .*/\1/p'); do
            plutil -remove "$name" "$app/Contents/Info.plist"
        done
    fi
    chmod -R go+rX "$app"
}

# Sets $signer. Names everything that is missing at once.
signing() {
    local found plist="$work/profile.plist" missing="" day
    found="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    case "$found" in *"\"Developer ID Application: "*"($team)\""*) ;; *) missing+=$'\n  the "Developer ID Application" certificate with its private key, in the Keychain of this Mac' ;; esac
    [ -f "$profile" ] || missing+=$'\n  the Developer ID profile for '"$id, saved as $profile"
    [ -z "$missing" ] || fail "signing for the Mac is not set up. Missing:$missing"
    read_profile "$profile" "$plist"
    day="$(plutil -extract ExpirationDate raw "$plist")"
    [[ "$day" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]] || fail "the profile $profile expired on $day. Generate it again on Apple's site."
    signer="$(plutil -extract DeveloperCertificates.0 raw "$plist" | base64 -D | shasum | cut -c1-40 | tr a-f A-F)"
    case "$found" in *"$signer \"Developer ID Application: "*) ;; *) fail "the profile $profile was made for another certificate than the one in the Keychain." ;; esac
}
read_profile() {    # read_profile <file> <plist to write>
    security cms -D -i "$1" > "$2" 2>/dev/null || fail "the profile $1 cannot be read. Download it again."
    [ "$(value "$2" Platform:0)" = OSX ] && [ "$(value "$2" ProvisionsAllDevices)" = true ] || fail "the profile $1 is not a Developer ID profile for the Mac."
    [ "$(value "$2" Entitlements:com.apple.application-identifier)" = "$team.$id" ] || fail "the profile $1 is not for $team.$id."
}

# What the sources must say, because a flag that is compiled in cannot be read from the finished app:
# the key of the vault opens only for a finger, and only debug builds for a simulator know an exception.
source_rules() {    # source_rules <folder with the sources>
    local vault="$1/Core/DeviceVault.swift" flags
    [ "$(cd "$1" && grep -rl 'SecAccessControlCreateWithFlags' Core App Mac --include='*.swift' || true)" = Core/DeviceVault.swift ] || fail "the key's access rule is not made in Core/DeviceVault.swift alone."
    awk '/static func access\(\)/ { on = 1 } on { print } /guard let access/ { exit }' "$vault" | sed 's|//.*||; s/^[[:space:]]*//; s/[[:space:]]*$//' | grep . > "$work/access"
    [ "$(grep -c '^#if' "$work/access" || true)" = 1 ] && grep -q '^#if DEBUG && targetEnvironment(simulator)$' "$work/access" || fail "the access rule of the key has another condition than \"debug build for the simulator\"."
    flags="$(awk '/^#else/ { on = 1; next } /^#endif/ { on = 0 } on { print }' "$work/access")"
    [ "$flags" = 'let flags: SecAccessControlCreateFlags = [.privateKeyUsage,.biometryAny]' ] || fail "the key must need exactly [.privateKeyUsage,.biometryAny] (a finger). It says: $flags"
    # Four keys, all made in Core/DeviceVault.swift: the device key (access()), the key of the Access PIN (pinAccess()), and the
    # two keys of sharing with a person (shareAccess(), see Core/ShareKeys.swift).
    [ "$(cd "$1" && grep -rh 'accessControl:' Core App Mac --include='*.swift' | grep -c . || true)" = 4 ] &&
        [ "$(grep -c 'accessControl:' "$vault" || true)" = 4 ] &&
        [ "$(grep -cF 'SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:access(),authenticationContext:ctx)' "$vault" || true)" = 1 ] &&
        [ "$(grep -cF 'SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:pinAccess(),authenticationContext:ctx)' "$vault" || true)" = 1 ] &&
        [ "$(grep -cF 'SecureEnclave.P256.KeyAgreement.PrivateKey(compactRepresentable:false,accessControl:shareAccess())' "$vault" || true)" = 1 ] &&
        [ "$(grep -cF 'SecureEnclave.P256.Signing.PrivateKey(compactRepresentable:false,accessControl:shareAccess())' "$vault" || true)" = 1 ] ||
        fail "there must be exactly four Secure Enclave keys, all in Core/DeviceVault.swift: one made with access(), one with pinAccess(), and the two of sharing with shareAccess(). Another key, another place or another argument is not allowed."
    # The rule of the sharing keys: this device only, while it is unlocked, nobody asked, no condition at all.
    awk '/static func shareAccess\(\)/ { on = 1 } on { print } on && /return rule/ { exit }' "$vault" | sed 's|//.*||; s/^[[:space:]]*//; s/[[:space:]]*$//' | grep . > "$work/shareaccess"
    [ "$(grep -c '^#' "$work/shareaccess" || true)" = 0 ] &&
        [ "$(grep -c 'SecAccessControlCreateWithFlags' "$work/shareaccess" || true)" = 1 ] &&
        grep -qF 'guard let rule = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,[.privateKeyUsage],&error) else {' "$work/shareaccess" ||
        fail "the rule of the sharing keys must be exactly [.privateKeyUsage] with kSecAttrAccessibleWhenUnlockedThisDeviceOnly and no condition (#if) in it."
    # The rule of the Access PIN key: only the PIN, only while this device has a passcode, no condition at all.
    awk '/static func pinAccess\(\)/ { on = 1 } on { print } /return rule/ { exit }' "$vault" | sed 's|//.*||; s/^[[:space:]]*//; s/[[:space:]]*$//' | grep . > "$work/pinaccess"
    [ "$(grep -c '^#' "$work/pinaccess" || true)" = 0 ] &&
        [ "$(grep -c 'SecAccessControlCreateWithFlags' "$work/pinaccess" || true)" = 1 ] &&
        grep -qF 'guard let rule = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,[.privateKeyUsage,.applicationPassword],&error) else {' "$work/pinaccess" ||
        fail "the rule of the Access PIN key must be exactly [.privateKeyUsage,.applicationPassword] with kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly and no condition (#if) in it."
    if grep -rnE 'CommandLine\.arguments' "$1/Core" "$1/App" "$1/Mac" --include='*.swift' | grep -v 'Mac/TouchSafeMac.swift:.*Clipboard.cleans(CommandLine.arguments)' >&2; then fail "the app looks at launch arguments other than the one that clears the clipboard."; fi
    # UPDATER only adds the updater, see Mac/Updates.swift. Any other condition is refused.
    if sed -E 's/-D UPDATER([^A-Za-z0-9_]|$)/\1/g' Mac/archive.sh | grep -nE -- '-D +[A-Z]|DEBUG' | grep -vE 'grep|awk|fail|source_rules|^[0-9]+:#' >&2; then fail "this script sets a compile condition other than UPDATER."; fi
}

# Everything that has to be true before the app leaves this Mac.
examine() {         # examine <app> <signed|unsigned>: $version, $build and $commit must be set
    local info="$1/Contents/Info.plist" file="$1/Contents/MacOS/TouchSafe" arch
    [ -f "$info" ] && [ -f "$file" ] || fail "this is not the TouchSafe app."
    is() { [ "$(value "$info" "$1")" = "$2" ] || fail "$1 is \"$(value "$info" "$1")\" and should be \"$2\"."; }
    is CFBundleIdentifier "$id"
    is CFBundleShortVersionString "$version"
    is CFBundleVersion "$build"
    is TouchSafeCommit "${commit:0:7}"
    is LSMinimumSystemVersion 15.0
    [ -s "$1/Contents/Resources/TouchSafe.icns" ] && [ -s "$1/Contents/Resources/PrivacyInfo.xcprivacy" ] || fail "the icon or the privacy manifest is missing."
    if grep -q UsageDescription "$info"; then fail "the app asks for a permission that it does not need."; fi
    [ "$(lipo -archs "$file" | tr ' ' '\n' | sort | xargs)" = "arm64 x86_64" ] || fail "the app is not built for Apple silicon and Intel."
    for arch in arm64 x86_64; do
        [ "$(xcrun vtool -arch "$arch" -show-build "$file" | awk '/minos/ { print $2 }')" = 15.0 ] || fail "the $arch part is not built for macOS 15."
    done
    # Only what comes with macOS, and in a signed build Sparkle from inside the app, with the settings of the updater.
    local own
    own="$(otool -L "$file" | awk 'NR > 1 && !/^\// { print $1 }' | grep -vE '^(/usr/lib/|/System/Library/)' | sort -u | xargs || true)"
    if [ "$2" = signed ]; then
        [ "$own" = "$sparkle" ] || { otool -L "$file" >&2; fail "the app needs something other than macOS and Sparkle."; }
        [ -s "$1/Contents/Resources/Sparkle-LICENSE.txt" ] || fail "Sparkle's license is not in the app."
        [ "$(updater_settings "$info")" != "{}" ] && [ "$(updater_settings "$info")" = "$(updater_settings Mac/Info.plist)" ] || fail "the settings of the updater are not those of Mac/Info.plist."
        bash Design/updates.sh signed "$1" > /dev/null || fail "a program in the app is not signed as Apple requires."
    else
        [ -z "$own" ] || { otool -L "$file" >&2; fail "the app needs something that does not come with macOS."; }
        [ ! -e "$1/Contents/Frameworks" ] && [ "$(updater_settings "$info")" = "{}" ] || fail "an unsigned build has a part of the updater."
    fi
    # Demo data, the fixed key of the tests, and the launch arguments that pick a demo screen.
    nm -a "$file" > "$work/symbols" 2>/dev/null || true
    strings -a "$file" > "$work/strings"
    nm -u -arch arm64 "$file" > "$work/uses"
    grep -q AppModel "$work/strings" || fail "the list of names is not usable."
    if grep -m 5 -E 'Demo|Offscreen|Harbor Bank,|Northwind Gold|Cedar Travel|NOT A REAL CARD|4539000012344821|371200345641007|a demo key|firstLockedOut|firstTurnedOff|lostPhoto|-demo\b|-screen\b' "$work/symbols" "$work/strings" >&2; then
        fail "the app contains demo code, demo cards, a launch argument for a demo screen or a fixed test key."
    fi
    if grep -m 3 '/Us''ers/' "$work/strings" >&2; then fail "the app contains a folder name from this Mac."; fi
    grep -q '_SecAccessControlCreateWithFlags' "$work/uses" && grep -q '_kSecAttrAccessibleWhenUnlockedThisDeviceOnly' "$work/uses" || fail "the app never makes the access rule of its key, or it does not stay on this Mac."
    if [ "$2" = signed ]; then rights "$1"; signature "$1"; fi
}
updater_settings() { plutil -convert json -o - "$1" | jq -S 'with_entries(select(.key | startswith("SU")))'; }
rights() {
    local own="$work/rights.plist"
    codesign -d --entitlements - --xml "$1" > "$own" 2>/dev/null || fail "the app is not signed."
    # Exactly the ones in the file, which names only TouchSafe's own container and Keychain group.
    [ "$(plutil -convert json -o - "$own" | jq -S .)" = "$(plutil -convert json -o - Mac/TouchSafe.entitlements | jq -S .)" ] || fail "the app carries other rights than Mac/TouchSafe.entitlements."
}
signature() {
    local facts
    codesign --verify --deep --strict "$1" 2> "$work/verify" || { cat "$work/verify" >&2; fail "the signature is broken."; }
    facts="$(codesign -dvv "$1" 2>&1)"
    case "$facts" in *"Authority=Developer ID Application: "*"($team)"*) ;; *) fail "the app is not signed with the Developer ID certificate of team $team." ;; esac
    case "$facts" in *"flags="*"runtime"*) ;; *) fail "the hardened runtime is off." ;; esac
    case "$facts" in *"Timestamp="*) ;; *) fail "the signature has no time stamp." ;; esac
    read_profile "$1/Contents/embedded.provisionprofile" "$work/embedded.plist"
}

sources() {         # the commit, in a folder of its own: nobody can change it meanwhile
    mkdir -p "$work/tree"
    git archive "$1" iOS/TouchSafe.xcodeproj App Core Mac | tar -x -C "$work/tree"
}
make_signed() {        # make_signed [replace]
    local changed folder old=""
    changed="$(git status --porcelain --untracked-files=all)"
    [ -z "$changed" ] || { echo "$changed" | head -10 >&2; fail "these files are not committed. Commit them first, so every build can be traced to a commit."; }
    name_version
    folder="$builds/$version"
    # Never written over by itself: the image of a version may have been handed out already.
    if [ -e "$folder" ]; then
        [ "${1:-}" = replace ] || fail "$folder has a disk image of version $version already (build $(sed -n 's/^build  *//p' "$folder/about.txt" 2>/dev/null)). To make it again, run: bash Mac/archive.sh --replace"
        old="$folder"
    fi
    # Taken only now, after the refusal above, and written down at once: see reserve_number in number.sh.
    build="$(reserve_number "$commit" "$version" mac)"
    signing
    # Before the long build: the update key is there and is the one whose public half is in Mac/Info.plist.
    bash Design/updates.sh key "$updates"
    sources "$commit"
    source_rules "$work/tree"
    bash Design/updates.sh fetch "$work/sparkle"
    build "$work/tree" "$work/sparkle"
    cp "$profile" "$app/Contents/embedded.provisionprofile"
    chmod -R go+rX "$app"
    # Sparkle is signed from the inside out before the app, which is signed last.
    bash Design/updates.sh embed "$work/sparkle" "$app" "$signer" --timestamp
    codesign --force --sign "$signer" --options runtime --timestamp --entitlements Mac/TouchSafe.entitlements "$app"
    examine "$app" signed
    # macOS stops an app at once whose rights do not fit its profile. A copy is started, without a window and
    # without touching anything, because stapling fails for an app that was started.
    ditto "$app" "$work/trial/TouchSafe.app"
    "$work/trial/TouchSafe.app/Contents/MacOS/TouchSafe" --clear-clipboard -1 0 || fail "macOS does not start the signed app. Its rights and its profile do not fit."
    mkdir -p "$work/done"
    bash Design/dmg.sh "$app" "$signer" "$work/done"
    look_inside "$work/done/TouchSafe-$version.dmg"
    # The list of updates for this version, signed with the update key, beside the image it names.
    bash Design/updates.sh appcast "$updates" "$work/done/TouchSafe-$version.dmg"
    {
        echo "app      TouchSafe for the Mac ($id)"
        echo "version  $version"
        echo "build    $build"
        echo "commit   $commit"
        echo "branch   $(git rev-parse --abbrev-ref HEAD)"
        echo "sha256   $(shasum -a 256 < "$work/done/TouchSafe-$version.dmg" | cut -d' ' -f1)"
        echo "appcast  $(shasum -a 256 < "$work/done/appcast.xml" | cut -d' ' -f1)"
    } > "$work/done/about.txt"
    mkdir -p "$builds"
    # --replace: the old image goes only now that the new one is finished and checked.
    if [ -n "$old" ]; then mv "$old" "$work/replaced"; fi
    mv "$work/done" "$folder"
    echo "ok     signed, notarized and checked, nothing installed: $folder/TouchSafe-$version.dmg and $folder/appcast.xml"
    echo "       Attach both to the release v$version."
}
# The app is taken out of the image, because that is what somebody gets. Sets $app.
look_inside() {     # look_inside <image>: $version, $build and $commit must be set
    xcrun stapler validate -q "$1" || fail "Apple's ticket is missing from the image."
    mount="$work/image"
    mkdir -p "$mount"
    hdiutil attach "$1" -readonly -nobrowse -noautoopen -quiet -mountpoint "$mount"
    ditto "$mount/TouchSafe.app" "$work/inside/TouchSafe.app"
    hdiutil detach "$mount" -quiet; mount=""
    app="$work/inside/TouchSafe.app"
    xcrun stapler validate -q "$app" || fail "Apple's ticket is missing from the app."
    examine "$app" signed
    spctl --assess --type execute "$app" || fail "macOS would not open this app on another Mac."
}
find_build() {      # find_build <version>: sets $version, $build, $commit and $image
    [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
    version="$1"; image="$builds/$1/TouchSafe-$1.dmg"
    [ -f "$image" ] && [ -f "$builds/$1/about.txt" ] || fail "there is no build $1 in $builds."
    [ "$(sed -n 's/^sha256  *//p' "$builds/$1/about.txt")" = "$(shasum -a 256 < "$image" | cut -d' ' -f1)" ] || fail "$image changed after it was made."
    build="$(sed -n 's/^build  *//p' "$builds/$1/about.txt")"; commit="$(sed -n 's/^commit  *//p' "$builds/$1/about.txt")"
    [ -n "$build" ] && [ -n "$commit" ] || fail "$builds/$1/about.txt does not name its build number and commit."
}
install_app() {
    local place=/Applications/TouchSafe.app
    find_build "$1"
    look_inside "$image"
    [ -w /Applications ] || fail "this account cannot write to /Applications."
    if [ -e "$place" ] || [ -L "$place" ]; then
        if [ -L "$place" ] || [ "$(value "$place/Contents/Info.plist" CFBundleIdentifier)" != "$id" ]; then fail "something else is at $place. Nothing was changed."; fi
        if pgrep -x -u "$(id -u)" TouchSafe > /dev/null; then fail "TouchSafe is open, or still has a copied number to clear. Quit it, wait 30 seconds and try again."; fi
        mv "$place" "$work/old.app"
    fi
    if ! ditto "$app" "$place"; then
        rm -rf "$place"
        if [ -d "$work/old.app" ]; then mv "$work/old.app" "$place"; fi
        fail "the app could not be copied. The old one is back in its place."
    fi
    echo "ok     TouchSafe $version is in /Applications. It was not started."
}

case "$#:${1:-}" in
0:) make_signed ;;
1:--replace) make_signed replace ;;
1:unsigned) name_version; build="$(trial_number "$commit")"; source_rules .; build .; examine "$app" unsigned
    echo "ok     $version ($build) unsigned: it builds and passes every check that needs no signature. Nothing was kept." ;;
1:version) name_version; build="$(next_number "$commit" "$version")"; echo "$version ($build) from commit ${commit:0:7}" ;;
2:check) find_build "$2"; look_inside "$image"; echo "ok     check $2" ;;
2:install) install_app "$2" ;;
*) usage ;;
esac
