#!/bin/bash
# Makes the iPhone and iPad app for TestFlight from the last commit.
#   bash iOS/archive.sh                   a signed build in dist/ios/<version>-<build>; sends nothing
#   bash iOS/archive.sh unsigned          the same build without signing, to try it; keeps nothing
#   bash iOS/archive.sh check <name>      looks at a finished build again, such as 1.5.0-2026121902
#   bash iOS/archive.sh upload            shows the builds that could be sent; sends nothing
#   bash iOS/archive.sh upload <name>     sends that build to App Store Connect
#   bash iOS/archive.sh version           says the version, the next build number and the commit
# The version is the one in the Xcode project, such as 1.5.0, set by hand. The build number is the
# day and a serial, such as 2026121902, see number.sh; the Mac app of the same commit gets the same
# one. Apple takes every build number once, and only a higher one than before.
#
# The app has exactly the rights in iOS/Config/TouchSafe.entitlements: its own iCloud container and its own Keychain
# group. rights() below knows them and refuses every other one. The profile in signing/ has to allow the container.
#
# Signing needs two things, and uploading needs two more. signing/ is not in git.
#   an Apple Distribution certificate with its private key, in the Keychain
#   signing/TouchSafe-AppStore.mobileprovision   an App Store Connect profile made with it
#       (TOUCHSAFE_IOS_PROFILE names another file)
#   an App Store Connect API key, in the Keychain as one line without its BEGIN and
#   END lines, with the key ID as the account
#   signing/upload.txt                          where that key is; nothing in it is secret:
#       service <name of the Keychain entry>
#       key     <key ID>
#       issuer  <issuer ID>
#
# From a shell that is itself sandboxed, put TOUCHSAFE_SANDBOXED=1 in front, or the
# compiler stops with "malformed response".
#
# Never add -allowProvisioningUpdates here. It lets Xcode change the App ID, and
# a changed App ID invalidates the profiles that are made for it.
set -euo pipefail
umask 077
# Only the tools that come with macOS. Xcode's export starts rsync by its name,
# and another rsync, such as the one from Homebrew, makes it fail.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.."
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
team=J946N9KNJQ
id=com.rapidcrush.touchsafe
profile="${TOUCHSAFE_IOS_PROFILE:-signing/TouchSafe-AppStore.mobileprovision}"
builds=dist/ios
project=iOS/TouchSafe.xcodeproj/project.pbxproj
work="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/touchsafe-archive.XXXXXXXX")" && pwd -P)"
trap 'rm -rf "$work"' EXIT
fail() { echo "FAILED $1" >&2; exit 1; }
usage() { sed -n '3,8s/^# \{0,1\}//p' iOS/archive.sh >&2; exit 2; }
value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }     # nothing when it is missing
part() { plutil -extract "$2" xml1 -o - "$1" 2>/dev/null || true; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
. ./number.sh

xcode() {
    xcodebuild -version > "$work/xcode" 2>&1 || fail "Xcode is missing. Install it from the App Store and open it once."
}
clean() {
    local changed
    changed="$(git status --porcelain --untracked-files=all)"
    [ -z "$changed" ] || { echo "$changed" | head -10 >&2; fail "these files are not committed. Commit them first, so every build can be traced to a commit."; }
}

# Sets $uuid and $signer. Names everything that is missing at once.
signing() {
    local found plist="$work/profile.plist" missing="" day
    found="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    case "$found" in *"\"Apple Distribution: "*"($team)\""*) ;; *)
        missing+=$'\n  the "Apple Distribution" certificate with its private key, in the Keychain of this Mac' ;; esac
    [ -f "$profile" ] || missing+=$'\n  the App Store Connect profile for '"$id, saved as $profile"
    [ -z "$missing" ] || fail "signing for the iPhone is not set up on this Mac. Missing:$missing"
    read_profile "$profile" "$plist"
    uuid="$(value "$plist" UUID)"
    day="$(plutil -extract ExpirationDate raw "$plist")"
    [[ "$day" > "$(now)" ]] || fail "the profile $profile expired on $day. Generate it again on Apple's site."
    # The profile has to name the certificate that is in the Keychain.
    signer="$(plutil -extract DeveloperCertificates.0 raw "$plist" | base64 -D | shasum | cut -c1-40 | tr a-f A-F)"
    case "$found" in *"$signer \"Apple Distribution: "*) ;; *)
        fail "the profile $profile was made for another certificate than the one in the Keychain. Edit it on Apple's site, choose this certificate and download it again." ;; esac
}
# Decodes a profile and refuses any that is not for App Store Connect and this app.
# It may offer more than the app uses: the app asks for less, and that is allowed.
read_profile() {    # read_profile <file> <plist to write>
    security cms -D -i "$1" > "$2" 2>/dev/null || fail "the profile $1 cannot be read. Download it again."
    [ "$(value "$2" Platform:0)" = iOS ] || fail "the profile $1 is not for iOS."
    [ -z "$(value "$2" ProvisionedDevices)$(value "$2" ProvisionsAllDevices)" ] && [ "$(value "$2" Entitlements:get-task-allow)" != true ] ||
        fail "the profile $1 is not an App Store Connect profile."
    [ "$(value "$2" Entitlements:application-identifier)" = "$team.$id" ] || fail "the profile $1 is not for $team.$id."
    case "$(value "$2" Entitlements:com.apple.developer.icloud-container-identifiers)" in *" iCloud.$id"*) ;; *)
        fail "the profile $1 does not include the iCloud container iCloud.$id." ;; esac
}
# Xcode finds a profile only in its own folder.
install_profile() {
    local folder="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
    if [ ! -f "$folder/$uuid.mobileprovision" ]; then
        echo "Copying the profile to Xcode's profile folder."
        mkdir -p "$folder"
        cp "$profile" "$folder/$uuid.mobileprovision"
    fi
}

run() {             # run <what it does> <command…>: keeps the log, shows only errors
    local what="$1"; shift
    echo "${what}…"
    mkdir -p "$builds"
    if ! "$@" > "$builds/last.log" 2>&1; then
        grep -E '(^|: )error: ' "$builds/last.log" | sed "s|^.*/tree/||" | sort -u | head -20 >&2 || true
        export_reason >&2
        fail "that did not work. The whole log is in $builds/last.log"
    fi
}
# A failed export says little more than "Copy failed". Its own logs say why:
# the last command that Xcode ran, and what it answered.
export_reason() {
    local logs
    logs="$(sed -n 's/.*Created bundle at path "\(.*\)".*/\1/p' "$builds/last.log" | tail -1)"
    if [ -z "$logs" ] || [ ! -d "$logs" ]; then return 0; fi
    if [ -s "$logs/IDEDistributionPipeline.log" ]; then
        echo "Xcode's last step:"
        awk '/\] (Running|invoking) /{ text = "" } { text = text $0 "\n" } END { printf "%s", text }' "$logs/IDEDistributionPipeline.log" |
            sed -E 's/^[0-9-]+ [0-9:]+ [+]0000 +(\[MT\] )?/  /' | cut -c1-300 | tail -15
    fi
    echo "Xcode's export logs: $logs"
}
archive() {         # archive <build settings…>
    local extra=()
    # Inside another sandbox the compiler cannot start its own to expand macros.
    if [ -n "${TOUCHSAFE_SANDBOXED:-}" ]; then extra+=('OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox'); fi
    # A copy of the commit: nobody can change it meanwhile, and no file that
    # git ignores and no folder name from this Mac gets into the app.
    mkdir -p "$work/tree"
    git archive "$commit" iOS App Core | tar -x -C "$work/tree"
    source_rules
    run "Building $version ($build) from commit ${commit:0:7}" nice xcodebuild archive \
        -project "$work/tree/iOS/TouchSafe.xcodeproj" -scheme TouchSafe -configuration Release -destination 'generic/platform=iOS' \
        -archivePath "$work/TouchSafe.xcarchive" -derivedDataPath "$work/derived" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" TOUCHSAFE_COMMIT="${commit:0:7}" "$@" ${extra[@]+"${extra[@]}"}
}
export_ipa() {
    local options="$work/export.plist"
    plutil -create xml1 "$options"
    plutil -insert method -string app-store-connect "$options"
    plutil -insert destination -string export "$options"
    plutil -insert teamID -string "$team" "$options"
    plutil -insert signingStyle -string manual "$options"
    plutil -insert signingCertificate -string "$signer" "$options"
    plutil -insert provisioningProfiles -json "{\"$id\":\"$uuid\"}" "$options"
    plutil -insert manageAppVersionAndBuildNumber -bool false "$options"
    run "Packing it for App Store Connect" nice xcodebuild -exportArchive -archivePath "$work/TouchSafe.xcarchive" -exportPath "$work/export" -exportOptionsPlist "$options"
    [ -f "$work/export/TouchSafe.ipa" ] || fail "Xcode made no TouchSafe.ipa. The log is in $builds/last.log"
}

# What the committed sources and the project must say, looked at before anything is built.
# The built app is looked at again below, but a flag that is compiled in cannot be read from
# the finished app, so the place where it is set has to be read here.
source_rules() {
    local vault="$work/tree/Core/DeviceVault.swift" device flags settings
    # The Secure Enclave key opens only for a face or a finger. A simulator cannot make such a
    # key, so the weaker flags are allowed there and only there: in a debug build for the simulator.
    [ "$(grep -rl 'SecAccessControlCreateWithFlags' "$work/tree/Core" "$work/tree/App" || true)" = "$vault" ] ||
        fail "the key's access rule is made in more than one place, or not in Core/DeviceVault.swift. Look at it by hand before a build goes out."
    # Four keys, all made in Core/DeviceVault.swift: the device key (access()), the key of the Access PIN (pinAccess()), and the
    # two keys of sharing with a person (shareAccess(), see Core/ShareKeys.swift).
    [ "$(grep -rh 'accessControl:' "$work/tree/Core" "$work/tree/App" | grep -c . || true)" = 4 ] &&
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
    awk '/static func pinAccess\(\)/ { on = 1 } on { print } /return rule/ { exit }' "$vault" |
        sed 's|//.*||; s/^[[:space:]]*//; s/[[:space:]]*$//' | grep . > "$work/pinaccess"
    [ "$(grep -c '^#' "$work/pinaccess" || true)" = 0 ] &&
        [ "$(grep -c 'SecAccessControlCreateWithFlags' "$work/pinaccess" || true)" = 1 ] &&
        grep -qF 'guard let rule = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,[.privateKeyUsage,.applicationPassword],&error) else {' "$work/pinaccess" ||
        fail "the rule of the Access PIN key must be exactly [.privateKeyUsage,.applicationPassword] with kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly and no condition (#if) in it."
    awk '/static func access\(\)/ { on = 1 } on { print } /guard let access/ { exit }' "$vault" |
        sed 's|//.*||; s/^[[:space:]]*//; s/[[:space:]]*$//' | grep . > "$work/access"
    [ "$(grep -c '^#if' "$work/access" || true)" = 1 ] && [ "$(grep -c '^#if DEBUG && targetEnvironment(simulator)$' "$work/access" || true)" = 1 ] ||
        fail "the access rule of the key has a condition other than \"debug build for the simulator\"."
    flags="$(awk '/^#else/ { on = 1; next } /^#endif/ { on = 0 } on { print }' "$work/access")"
    [ "$flags" = 'let flags: SecAccessControlCreateFlags = [.privateKeyUsage,.biometryAny]' ] ||
        fail "outside the simulator the key must need exactly [.privateKeyUsage,.biometryAny] (a face or a finger). It says: $flags"
    # Anything that lets a passcode, a watch or a password open the key is wrong in every branch.
    if grep -qE '\.(devicePasscode|userPresence|biometryCurrentSet|applicationPassword|watch|or|and)\b' "$work/access"; then
        fail "the access rule of the key mentions a way in other than a face or a finger."
    fi
    # Debug conditions and the test switch decide what is compiled. Release must set none.
    settings="$(grep -E '/\* Release \*/ = \{isa = XCBuildConfiguration' "$work/tree/$project" || true)"
    [ "$(printf '%s\n' "$settings" | grep -c . || true)" = 3 ] || fail "the project's Release settings were not found."
    if printf '%s\n' "$settings" | grep -qE 'SWIFT_ACTIVE_COMPILATION_CONDITIONS|GCC_PREPROCESSOR_DEFINITIONS|OTHER_SWIFT_FLAGS'; then
        fail "the Release settings in the project set a compile condition or a flag. This build must have none."
    fi
    # One file of rights, named once for Debug and once for Release, with exactly what the app needs.
    device="$(cd "$work/tree" && find . -name '*.entitlements')"
    [ "$device" = "./iOS/Config/TouchSafe.entitlements" ] || fail "the rights have to be in iOS/Config/TouchSafe.entitlements and nowhere else. Found: $device"
    [ "$(grep -o 'CODE_SIGN_ENTITLEMENTS = [^;]*' "$work/tree/$project" | sort | uniq -c | sed 's/^ *//')" = "2 CODE_SIGN_ENTITLEMENTS = Config/TouchSafe.entitlements" ] ||
        fail "the project does not use iOS/Config/TouchSafe.entitlements for Debug and Release."
    sed "s/\$(AppIdentifierPrefix)/$team./" "$work/tree/iOS/Config/TouchSafe.entitlements" > "$work/wanted.plist"
    own_rights "$work/wanted.plist"
}

# Everything that has to be true before Apple or a phone sees the app.
examine() {         # examine <app> <dSYM> <signed|unsigned>: $version, $build and $commit must be set
    local app="$1" symbols="$2/Contents/Resources/DWARF/TouchSafe" info="$1/Info.plist" file="$1/TouchSafe" key
    [ -f "$info" ] && [ -f "$file" ] || fail "this is not the TouchSafe app."
    is() { [ "$(value "$info" "$1")" = "$2" ] || fail "$1 is \"$(value "$info" "$1")\" and should be \"$2\"."; }
    is CFBundleIdentifier "$id"
    is CFBundleShortVersionString "$version"
    is CFBundleVersion "$build"
    is TouchSafeCommit "${commit:0:7}"
    is CFBundleSupportedPlatforms:0 iPhoneOS
    # 1 is the iPhone and 2 the iPad.
    is UIDeviceFamily:0 1
    is UIDeviceFamily:1 2
    is UIDeviceFamily:2 ""
    is UIRequiresFullScreen ""
    is CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName AppIcon
    # iOS shows these when it asks for permission. Without the first, Face ID is refused; without the last, iOS ends the app
    # when Save Image is chosen in the share sheet.
    is NSPhotoLibraryUsageDescription ""
    for key in NSFaceIDUsageDescription NSCameraUsageDescription NSPhotoLibraryAddUsageDescription; do
        [ -n "$(value "$info" "$key")" ] || fail "the text $key is missing. iOS shows it when it asks for permission."
    done
    # The app declares that it uses only exempt encryption.
    [ "$(plutil -extract ITSAppUsesNonExemptEncryption raw -expect bool "$info" 2>/dev/null || true)" = false ] ||
        fail "the app does not declare ITSAppUsesNonExemptEncryption as false, so every build would wait for an answer in TestFlight."
    [ "$(lipo -archs "$file")" = arm64 ] || fail "the app is not built for the iPhone and iPad alone."

    # The finished app has no symbol names left, so demo code is looked up in
    # the symbols that were saved from the very same build.
    [ -f "$symbols" ] && [ "$(xcrun dwarfdump --uuid "$file" | cut -d' ' -f2)" = "$(xcrun dwarfdump --uuid "$symbols" | cut -d' ' -f2)" ] ||
        fail "the saved symbols are not from this build."
    nm -a "$symbols" > "$work/symbols"
    strings -a "$file" > "$work/strings"
    nm -u "$file" > "$work/uses"
    grep -q AppModel "$work/symbols" || fail "the saved symbols are not usable."
    # check.sh demo looks for the same in its own Release build. This looks at the bytes that go out.
    # The first words are the demo code and its made-up cards; the rest are the launch arguments
    # that pick a demo screen, and the fixed key that stands in for the Secure Enclave in tests.
    if grep -m 5 -E 'Demo|Harbor Bank,|Northwind Gold|Cedar Travel|NOT A REAL CARD|4539000012344821|371200345641007|a demo key|firstLockedOut|firstTurnedOff|lostPhoto|-demo\b|-screen\b' "$work/symbols" "$work/strings" >&2; then
        fail "the app contains demo code, demo cards, a launch argument for a demo screen or a fixed test key."
    fi
    if grep -m 3 '/Us''ers/' "$work/strings" >&2; then fail "the app contains a folder name from this Mac."; fi
    # The Secure Enclave key is made with an access rule (the source says which; source_rules read it).
    # Here: the app does call it, and this is a device build, which is where the rule has no exception.
    grep -q '_SecAccessControlCreateWithFlags' "$work/uses" || fail "the app never makes the access rule of its key."
    grep -q '_kSecAttrAccessibleWhenUnlockedThisDeviceOnly' "$work/uses" || fail "the key's rule does not keep it on this device."
    is DTPlatformName iphoneos

    privacy "$app/PrivacyInfo.xcprivacy"
    rights "$app" "$3"
    if [ "$3" = signed ]; then signature "$app"; fi
}
# Apple does not accept an app that uses one of these and does not say why.
privacy() {
    local manifest="$1" declared pattern category
    [ -f "$manifest" ] || fail "the privacy manifest is missing from the app."
    [ "$(value "$manifest" NSPrivacyTracking)" = false ] || fail "the privacy manifest does not say that the app does no tracking."
    declared="$(value "$manifest" NSPrivacyAccessedAPITypes)"
    while read -r category pattern; do
        if grep -qE -- "$pattern" "$work/uses" "$work/strings"; then
            case "$declared" in *"NSPrivacyAccessedAPICategory$category"*) ;; *)
                fail "the app uses something that the privacy manifest must explain: NSPrivacyAccessedAPICategory$category." ;; esac
        fi
    done <<'END'
FileTimestamp ^_(NSFile(Modification|Creation)Date|NSURL(ContentModification|Creation)DateKey|f?l?stat(at)?)$
SystemBootTime ^(_mach_absolute_time|systemUptime)$
DiskSpace ^_(NSURLVolume(Available|Total)Capacity.*|NSFileSystem(Free)?Size|f?statv?fs)$
ActiveKeyboards ^activeInputModes$
UserDefaults ^_OBJC_CLASS_\$_NSUserDefaults$
END
}
# Its own iCloud container, in Apple's production environment, its own Keychain group, and nothing that belongs to another app.
own_rights() {      # own_rights <plist>
    local key
    for key in icloud-container-identifiers ubiquity-container-identifiers; do only "$1" "com.apple.developer.$key" "iCloud.$id"; done
    only "$1" com.apple.developer.icloud-services CloudDocuments
    only "$1" keychain-access-groups "$team.$id"
    [ "$(value "$1" com.apple.developer.icloud-container-environment)" = Production ] || fail "the app does not use the production environment of iCloud."
}
only() {            # only <plist> <key> <the one value of that list>
    [ "$(value "$1" "$2:0")" = "$3" ] && [ -z "$(value "$1" "$2:1")" ] || fail "the right $2 has to be exactly $3."
}
rights() {          # rights <app> <signed|unsigned>
    local own="$work/rights.plist" key
    if [ "$2" = unsigned ]; then
        # Nothing is signed, so nothing carries rights. source_rules already read the file they come from.
        return 0
    fi
    codesign -d --entitlements - --xml "$1" > "$own" 2>/dev/null || fail "the app is not signed."
    [ -n "$(value "$own" application-identifier)" ] || fail "the app was signed without its identity."
    [ "$(value "$own" application-identifier)" = "$team.$id" ] || fail "the app is signed for \"$(value "$own" application-identifier)\"."
    [ "$(value "$own" get-task-allow)" != true ] || fail "the app is signed for debugging."
    plutil -convert xml1 -o - "$own" | sed -n 's/.*<key>\(.*\)<\/key>.*/\1/p' > "$work/keys"
    while read -r key; do
        case "$key" in
        application-identifier|com.apple.developer.team-identifier|get-task-allow|beta-reports-active) ;;
        keychain-access-groups|com.apple.developer.icloud-container-identifiers|com.apple.developer.ubiquity-container-identifiers) ;;
        com.apple.developer.icloud-services|com.apple.developer.icloud-container-environment) ;;
        *) fail "the app asks for a right it should not have: $key" ;;
        esac
    done < "$work/keys"
    own_rights "$own"
}
signature() {
    local facts
    codesign --verify --deep --strict "$1" 2> "$work/verify" || { cat "$work/verify" >&2; fail "the signature is broken."; }
    facts="$(codesign -dvv "$1" 2>&1)"
    case "$facts" in *"Authority=Apple Distribution: "*"($team)"*) ;; *) fail "the app is not signed with the Apple Distribution certificate of team $team." ;; esac
    [ -f "$1/embedded.mobileprovision" ] || fail "the app has no profile inside."
    read_profile "$1/embedded.mobileprovision" "$work/embedded.plist"
}

# The .ipa is what Apple gets, so the app is taken out of it and not out of the archive.
examine_build() {   # examine_build <folder with the .ipa and the archive>: $version, $build and $commit must be set
    local inside="$work/inside"
    mkdir -p "$inside"
    ditto -x -k "$1/TouchSafe.ipa" "$inside" || fail "TouchSafe.ipa cannot be opened."
    examine "$inside/Payload/TouchSafe.app" "$1/TouchSafe.xcarchive/dSYMs/TouchSafe.app.dSYM" signed
}
find_build() {      # find_build <version>-<build>: sets $folder, $version, $build and $commit
    [[ "$1" =~ ^([0-9]+\.[0-9]+\.[0-9]+)-([0-9]+)$ ]] || usage
    version="${BASH_REMATCH[1]}"; build="${BASH_REMATCH[2]}"
    folder="$builds/$1"
    [ -f "$folder/TouchSafe.ipa" ] && [ -f "$folder/about.txt" ] || fail "there is no build $1 in $builds."
    [ "$(sed -n 's/^sha256  *//p' "$folder/about.txt")" = "$(shasum -a 256 < "$folder/TouchSafe.ipa" | cut -d' ' -f1)" ] ||
        fail "$folder/TouchSafe.ipa changed after it was made."
    commit="$(sed -n 's/^commit  *//p' "$folder/about.txt")"
    [ "$(sed -n 's/^build  *//p' "$folder/about.txt")" = "$build" ] && [ -n "$commit" ] || fail "$folder/about.txt does not name build $build and its commit."
}
# Looks at the commit and names the version, before anything on this Mac is asked or changed.
start_build() {
    xcode
    clean
    commit="$(git rev-parse HEAD)"
    version="$(project_version "$commit")"
}

make_signed() {
    start_build
    build="$(reserve_number "$commit" "$version" ios)"         # written down at once: see reserve_number in number.sh
    folder="$builds/$version-$build"
    [ ! -e "$folder" ] || fail "$folder exists already. Each build number is used once; to make this one again, move that folder away and its line out of dist/builds.txt of the main checkout first."
    signing
    install_profile
    archive CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$signer" PROVISIONING_PROFILE_SPECIFIER="$uuid"
    export_ipa
    mkdir -p "$work/done"
    mv "$work/TouchSafe.xcarchive" "$work/export/TouchSafe.ipa" "$work/done/"
    examine_build "$work/done"
    {
        echo "app      TouchSafe for iPhone and iPad ($id)"
        echo "version  $version"
        echo "build    $build"
        echo "commit   $commit"
        echo "branch   $(git rev-parse --abbrev-ref HEAD)"
        echo "sha256   $(shasum -a 256 < "$work/done/TouchSafe.ipa" | cut -d' ' -f1)"
    } > "$work/done/about.txt"
    mkdir -p "$builds"
    mv "$work/done" "$folder"
    echo "ok     signed and checked, nothing sent: $folder/TouchSafe.ipa"
    echo "To send it to Apple: bash iOS/archive.sh upload $version-$build"
}
make_unsigned() {
    start_build
    build="$(trial_number "$commit")"
    archive CODE_SIGNING_ALLOWED=NO
    examine "$work/TouchSafe.xcarchive/Products/Applications/TouchSafe.app" "$work/TouchSafe.xcarchive/dSYMs/TouchSafe.app.dSYM" unsigned
    echo "ok     $version ($build) unsigned: it builds and passes every check that needs no signature. Nothing was kept."
}
list_builds() {
    local each any=""
    for each in "$builds"/*/about.txt; do
        [ -f "$each" ] || continue
        any=1
        cat "$each"
        echo
    done
    [ -n "$any" ] || fail "there is no signed build yet. Make one with: bash iOS/archive.sh"
    echo "Nothing was sent. To send one: bash iOS/archive.sh upload <version>-<build>"
}
setting() { sed -n "s/^$1  *//p" signing/upload.txt 2>/dev/null | head -1 | tr -d '[:space:]' || true; }
# Writes the key where only this script and altool read it. Never to the screen
# and never into a command, where other programs could see it. It is gone when
# the script ends.
upload_key() {      # upload_key <service> <key ID>
    local file="$work/upload/AuthKey_$2.p8"
    mkdir -p "$work/upload"
    {
        echo "-----BEGIN PRIVATE"" KEY-----"
        security find-generic-password -s "$1" -a "$2" -w 2>/dev/null | fold -w 64
        echo
        echo "-----END PRIVATE"" KEY-----"
    } | grep . > "$file" || true
    openssl pkey -in "$file" -noout > /dev/null 2>&1 || fail "the Keychain has no usable key \"$1\" for the account $2."
}
# One question to App Store Connect. It only reads, and the token goes in where
# other programs cannot see it.
apple() {           # apple <path>
    printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -g -sS -f -m 60 -K - "https://api.appstoreconnect.apple.com$1"
}
# Apple would refuse a build number that it has, or one that is not higher than before, but only after the whole upload.
not_sent() {        # not_sent <key ID> <issuer ID>: $version and $build must be set
    local app found highest
    token="$(API_PRIVATE_KEYS_DIR="$work/upload" xcrun altool --generate-jwt --api-key "$1" --api-issuer "$2" 2>&1 | grep -Eo 'eyJ[A-Za-z0-9_-]+[.][A-Za-z0-9_-]+[.][A-Za-z0-9_-]+' | head -1 || true)"
    app="$(apple "/v1/apps?filter[bundleId]=$id" | jq -r --arg id "$id" '.data[] | select(.attributes.bundleId == $id).id' || true)"
    found="$(apple "/v1/apps/${app:-none}/buildUploads?limit=200" |
        jq -r '[.data[].attributes | select(.state.state != "FAILED") | .cfBundleVersion | tonumber? // empty] | max // 0' || true)"
    [ -n "$found" ] || fail "App Store Connect did not say which build numbers it has. Nothing was sent."
    [ "$build" -gt "$found" ] || fail "build $build is not higher than build $found, which App Store Connect has already. Commit, then build again for a new number."
}
upload() {
    local service key issuer token=""
    find_build "$1"
    if grep -q '^sent ' "$folder/about.txt"; then fail "build $1 was sent before, and Apple takes every build number once. Build again for a new number."; fi
    service="$(setting service)"; key="$(setting key)"; issuer="$(setting issuer)"
    [ -n "$service" ] && [[ "$key" =~ ^[A-Z0-9]+$ ]] && [[ "$issuer" =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]] ||
        fail "uploading is not set up on this Mac. signing/upload.txt must name the Keychain entry of the App Store Connect API key (service), its key ID (key) and the issuer ID (issuer)."
    upload_key "$service" "$key"
    not_sent "$key" "$issuer"
    examine_build "$folder"
    echo "Sending this to App Store Connect, team $team:"
    cat "$folder/about.txt"
    ls -l "$folder/TouchSafe.ipa" | awk '{ printf "size     %.1f MB\n", $5 / 1000000 }'
    # No time limit: it depends on the connection, and stopping halfway helps nobody.
    API_PRIVATE_KEYS_DIR="$work/upload" xcrun altool --upload-app -f "$folder/TouchSafe.ipa" -t ios --api-key "$key" --api-issuer "$issuer" ||
        fail "the upload did not work. Apple's answer is above."
    echo "sent     $(now)" >> "$folder/about.txt"
    echo "ok     sent. Apple mails when the build is ready in TestFlight."
}

case "$#:${1:-}" in
0:) make_signed ;;
1:unsigned) make_unsigned ;;
2:check) find_build "$2"; examine_build "$folder"; echo "ok     check $2" ;;
1:version) commit="$(git rev-parse HEAD)"; version="$(project_version)"; build="$(next_number "$commit" "$version")"; echo "$version ($build) from commit ${commit:0:7}" ;;
1:upload) list_builds ;;
2:upload) upload "$2" ;;
*) usage ;;
esac
