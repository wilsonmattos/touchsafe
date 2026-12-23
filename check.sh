#!/bin/bash
# Checks the rules of this project without signing or starting an app.
#   bash check.sh            every check
#   bash check.sh <word>...  some of them: ios layers names packages network logs red dashes
#                            private demo library reasons version number devices icon mac
# Ends with 0 when everything holds, 1 when a rule is broken, and 3 when a check could
# not be finished because a part of the app is not there yet. Waiting is not passing.
set -euo pipefail
cd "$(dirname "$0")"
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/touchsafe-check.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
project=iOS/TouchSafe.xcodeproj/project.pbxproj
plist=iOS/Config/Info.plist
waiting=0
fail() { echo "FAILED $1" >&2; exit 1; }
waits() { echo "WAITS  $1"; waiting=1; said=1; }

# Everything that git has or would take, so a new file counts before it is added.
tracked=()
while IFS= read -r -d '' f; do if [ -f "$f" ]; then tracked+=("$f"); fi; done < <(git ls-files -z --cached --others --exclude-standard)
core=(); app=(); words=()
for f in "${tracked[@]}"; do
    case "$f" in Core/*.swift) core+=("$f") ;; App/*.swift|Mac/*.swift) app+=("$f") ;; esac
    case "$f" in *.png|*.icns) ;; *) words+=("$f") ;; esac
done
# Prints every match and fails when there is one.
none() {        # none <name> <what is wrong> <pattern> <files...>
    local name="$1" wrong="$2" pattern="$3"; shift 3
    if [ $# = 0 ]; then fail "$name: no files to look at"; fi
    if grep -nE -- "$pattern" "$@" /dev/null >&2; then fail "$name: $wrong"; fi
}
# Prints every match of a pattern, in any case with i, as written with -. An empty pattern finds nothing.
# A pattern that grep cannot read is a broken check, never a pass: grep says 2 for it, and 1 only for no match.
found() {       # found <i|-> <pattern> <files...>
    local how="$1" pattern="$2" status=0; shift 2
    if [ -z "$pattern" ]; then return 1; fi
    if [ "$how" = i ]; then grep -niE -- "$pattern" "$@" /dev/null >&2 || status=$?; else grep -nE -- "$pattern" "$@" /dev/null >&2 || status=$?; fi
    case "$status" in 0) return 0 ;; 1) return 1 ;; esac
    fail "private: a pattern in ${list:-the private words} is not valid"
}
# The sources as they are in a release: without what is only compiled for tests, and without comments.
released() {
    awk 'FNR == 1 { depth = 0; off = 0 }
        /^[ \t]*#if/ { depth++; if (!off && $0 ~ /^[ \t]*#if DEBUG[ \t]*$/) off = depth }
        /^[ \t]*#else/ { if (off == depth) off = 0 }
        /^[ \t]*#endif/ { if (off == depth) off = 0; depth--; next }
        !off { sub(/(^|[ \t])\/\/.*/,""); print FILENAME ":" FNR ": " $0 }' "$@"
}

# Builds the project as it would be released, without signing. The vault and the picture maker are
# written separately: while they are missing, a copy of the project gets stand-ins that open nothing.
built=""
half=()
build() {
    if [ -n "$built" ]; then return; fi
    local place="$PWD" name
    for name in DeviceVaultService ImagePictureCleaner; do
        if ! grep -qE "(class|struct|actor) $name([^A-Za-z0-9_]|$)" "${core[@]}"; then half+=("$name"); fi
    done
    if [ ${#half[@]} -gt 0 ]; then
        place="$work/copy"; mkdir -p "$place"
        cp -R App Core iOS "$place/"
        for name in "${half[@]}"; do
            case "$name" in
            DeviceVaultService) cat > "$place/Core/StandInVault.swift" <<'SWIFT'
import Foundation
struct DeviceVaultService: VaultService {
    var exists: Bool { false }
    var unlockName: String { "Face ID" }
    func open(_ reason: String) async throws -> any VaultSession { throw LockProblem.notNow }
    func clearLockout() async throws { throw LockProblem.notNow }
    func setAside() async throws { throw LockProblem.notNow }
}
SWIFT
            ;;
            ImagePictureCleaner) cat > "$place/Core/StandInPictures.swift" <<'SWIFT'
import Foundation
struct ImagePictureCleaner: PictureCleaner { func clean(_ data: Data) async throws -> CleanPicture { throw LockProblem.notNow } }
SWIFT
            ;;
            esac
        done
    fi
    mkdir -p .build
    if ! xcodebuild build -project "$place/iOS/TouchSafe.xcodeproj" -scheme TouchSafe -configuration Release -sdk iphoneos \
        -destination 'generic/platform=iOS' -derivedDataPath "$work/release" CODE_SIGNING_ALLOWED=NO \
        OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox' > .build/release.log 2>&1; then
        grep -E 'error:|BUILD FAILED' .build/release.log | sort -u | head -20 >&2 || true
        fail "$1: does not build. The whole log is in .build/release.log"
    fi
    built="$work/release/Build/Products/Release-iphoneos/TouchSafe.app"
    [ -f "$built/TouchSafe" ] || fail "$1: the build left no app"
}
whole() {       # whole <name>: says so when stand-ins were needed
    if [ ${#half[@]} = 0 ]; then return; fi
    waits "$1: holds for this half, with stand-ins for ${half[*]}. Core does not have them yet"
}

# The one package, agreed on by the maintainer: Sparkle, which updates released copies of the Mac app. Exactly this
# version with exactly this checksum, downloaded only by Design/updates.sh for the signed build of Mac/archive.sh, and
# used only in Mac/Updates.swift inside #if UPDATER, which only that build sets. A new version changes both places.
sparkle_name=Sparkle
sparkle_version=2.11.0
sparkle_sum=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
# A use of Sparkle in Swift: an import of it or of one of its names (import class Sparkle.X), a name qualified with it,
# or one of its types, which begin with SPU or with SU and a word (SUAppcast). Not SU and capitals, as in SUPPORT.
sparkle_use='(^|[^A-Za-z_])(import +([a-z]+ +)?Sparkle|Sparkle[.][A-Za-z]|SPU[A-Z]|SU[A-Z][a-z])'
sparkle_only() {
    local f users=() setter=() all
    for f in "${core[@]}" "${app[@]}"; do if grep -qE "$sparkle_use|(^|[^A-Za-z_])UPDATER" "$f"; then users+=("$f"); fi; done
    [ "${users[*]:-}" = Mac/Updates.swift ] || fail "packages: Sparkle is used in ${users[*]:-no file}, and may be used only in Mac/Updates.swift"
    # Every use lies inside #if UPDATER, with no #else, so a build without the condition has none of it.
    all="$(awk -v use="$sparkle_use" '/^[ \t]*#if/ { depth++; if ($0 ~ /^[ \t]*#if UPDATER[ \t]*$/ && !on) on = depth }
        /^[ \t]*#else/ { if (on == depth) print FNR ": an #else of #if UPDATER" }
        /^[ \t]*#endif/ { if (on == depth) on = 0; depth--; next }
        !on && $0 ~ use { print FNR ": " $0 }' Mac/Updates.swift)"
    [ -z "$all" ] || { echo "$all" >&2; fail "packages: Mac/Updates.swift uses Sparkle outside #if UPDATER"; }
    # Pinned, and fetched from its own releases only.
    [ "$(grep -cxF "sparkle_version=$sparkle_version" Design/updates.sh)" = 1 ] && [ "$(grep -cxF "sparkle_sum=$sparkle_sum" Design/updates.sh)" = 1 ] ||
        fail "packages: Design/updates.sh does not pin Sparkle $sparkle_version by the checksum in check.sh"
    [ "$(grep -c 'curl ' Design/updates.sh)" = 1 ] && [ "$(grep -cF 'https://github.com/sparkle-project/Sparkle/releases/download/$sparkle_version/Sparkle-$sparkle_version.tar.xz' Design/updates.sh)" = 1 ] &&
        grep -qF 'sum_ok "$work/sparkle" || fail' Design/updates.sh || fail "packages: Design/updates.sh downloads something else, or uses the download without its checksum"
    # Only the signed build of the Mac app sets the condition and links the framework. In pieces, so this file does not find itself.
    for f in "${words[@]}"; do if grep -qE -- '-D UPD''ATER|-framework Spar''kle' "$f"; then setter+=("$f"); fi; done
    [ "${setter[*]:-}" = Mac/archive.sh ] || fail "packages: the updater is built in by ${setter[*]:-nothing}, and may be only by Mac/archive.sh"
    if grep -qi sparkle "$project"; then fail "packages: the iPhone app names Sparkle"; fi
}

check() {
    said=""
    local f
    case "$1" in
    ios)
        build ios
        local least
        least="$(plutil -extract MinimumOSVersion raw "$built/Info.plist")"
        [ "$least" = 18.0 ] || fail "ios: the app asks for iOS $least"
        whole ios ;;
    demo)
        build demo
        nm -a "$built/TouchSafe" > "$work/symbols" 2>/dev/null || true
        strings -a "$built/TouchSafe" > "$work/strings"
        # Types leave their names in the app even when the symbols are stripped.
        grep -q AppModel "$work/strings" || fail "demo: the list of names is not usable"
        if grep -m 5 -E 'Demo|Wallet|Harbor Bank,|NOT A REAL CARD|4539000012344821|AliveCount' "$work/symbols" "$work/strings" >&2; then fail "demo: the Release app contains demo code or demo cards"; fi
        whole demo ;;
    layers)
        none layers "a logic file imports a screen framework" '^[[:space:]]*(@[A-Za-z_]+ +)*(public +)?import +((struct|class|enum|func) +)?(SwiftUI|UIKit|AppKit|PhotosUI|VisionKit)\b' "${core[@]}"
        local screens=()
        for f in "${app[@]}"; do if [ "$f" != App/Live.swift ] && [ "$f" != Mac/Live.swift ]; then screens+=("$f"); fi; done
        none layers "a screen goes around AppModel" 'DeviceVault|\bImagePictureCleaner\b|\bVaultSession\b|\bVaultService\b|\bLAContext\b|import +(LocalAuthentication|Security|CryptoKit|CloudKit)\b|\bSecureEnclave\b|\bSec(Item|Key|Access)[A-Z]|\bUIPasteboard\b|[uU]biquit|\bNSMetadataQuery\b|\bCKContainer\b|model\.(services|phone|session)\b|\bServices\(' "${screens[@]}"
        # Their answers can come after a lock, so they come in at one place only (SystemPanel).
        local panels=()
        for f in "${app[@]}"; do case "$f" in App/SystemPanels.swift|Mac/DeskPanels.swift|Mac/SaveFile.swift) ;; *) panels+=("$f") ;; esac; done
        none layers "a panel of the system that a lock does not end; use choosesFile, movesFile, choosesPhoto or Desk.ask" '\.(fileImporter|fileMover|fileExporter|photosPicker)\(|\bPhotosPicker\(|\bPHPicker|UIDocumentPicker|[pP]anel\.(begin|runModal|beginSheetModal)\b' "${panels[@]}"
        # On the Mac each of these is a window of its own, outside the cover and open to a recording.
        local desk=(Mac/*.swift)
        while IFS= read -r f; do desk+=("$f"); done < Mac/shared.txt
        none layers "a screen of the Mac opens a window of its own; use sheetOver or Panel" '(^[[:space:]]*|[)}])\.(sheet|popover|alert|confirmationDialog|fullScreenCover|inspector)\(' "${desk[@]}" ;;
    names)
        # In pieces, so this file does not find itself. The design notes may tell where a thing came from.
        local other='Touch''OTP' bundle='rapidcrush\.touch''otp' files=()
        for f in "${words[@]}"; do case "$f" in Design/*) ;; *) files+=("$f") ;; esac; done
        none names "a container, key or header of the other app" "$bundle|$other/[a-z]+/[0-9]|\"$other" "${words[@]}"
        none names "the name of the other app" "$other" "${files[@]}" ;;
    packages)
        none packages "a package in the project" 'XCRemoteSwiftPackageReference|XCLocalSwiftPackageReference|XCSwiftPackageProductDependency|packageProductDependencies|packageReferences' "$project"
        for f in "${tracked[@]}"; do
            case "$f" in *Package.swift|*Package.resolved|*Podfile*|*Cartfile*|*.xcframework/*|*.framework/*|*.a|*.dylib|.gitmodules) fail "packages: $f" ;; esac
        done
        # Only frameworks that come with the system, and Sparkle.
        local known=' AppKit AVFoundation CommonCrypto CoreGraphics CoreImage CoreText CryptoKit Darwin Foundation ImageIO LinkPresentation LocalAuthentication Observation PhotosUI QuickLook QuickLookUI Security SwiftUI UIKit UniformTypeIdentifiers Vision VisionKit ' name
        sed -nE 's/^[[:space:]]*(@[A-Za-z_]+ +)*import +((struct|class|enum|func) +)?([A-Za-z_]+).*/\4/p' "${core[@]}" "${app[@]}" | sort -u > "$work/imports"
        [ -s "$work/imports" ] || fail "packages: no imports to look at"
        while IFS= read -r name; do
            case "$known $sparkle_name " in *" $name "*) ;; *) fail "packages: the app imports $name, which is not on the list in check.sh" ;; esac
        done < "$work/imports"
        sparkle_only ;;
    network)
        none network "a way to the network" '\bURLSession|\bURLRequest\b|\bNSURLConnection\b|\bURLProtocol\b|import +(Network|WebKit|SafariServices|CFNetwork|MultipeerConnectivity|NetworkExtension|StoreKit)\b|\bNW(Connection|Listener|Browser|PathMonitor)\b|\bWKWeb|\bAsyncImage\b|\bCF(Socket|Stream|HTTP)|\bgetStreamsToHost|\b(socket|getaddrinfo)\(|https?:/''/' "${core[@]}" "${app[@]}"
        none network "an exception for the network" 'NSAppTransportSecurity|NSLocalNetworkUsageDescription|NSBonjourServices' "$plist" Mac/Info.plist
        # The one exception: released copies of the Mac app ask GitHub once a day for the signed list of updates, through
        # Sparkle (see packages). Only from this address, sending nothing about the Mac, and installing only what the
        # update key signed. Every other address in the settings of the apps is refused.
        local feed='https://github.com/wilsonmattos/touchsafe/releases/latest/download/appcast.xml' key value
        if grep -nE 'https?:/''/' "$plist" Mac/Info.plist | grep -v '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http:/''/www.apple.com/DTDs/PropertyList-1.0.dtd">$' |
            grep -vF "<key>SUFeedURL</key><string>$feed</string>" >&2; then fail "network: an address in the settings of an app"; fi
        [ "$(plutil -extract SUFeedURL raw Mac/Info.plist)" = "$feed" ] || fail "network: the Mac app asks for updates elsewhere than $feed"
        plutil -extract SUPublicEDKey raw Mac/Info.plist | grep -Eqx '[A-Za-z0-9+/]{43}=' || fail "network: the Mac app has no update key"
        for key in SUEnableSystemProfiling=false SURequireSignedFeed=true SUVerifyUpdateBeforeExtraction=true SURequireFeedBundleIdentifier=true \
            SUAllowsKeyRotationBeforeExtraction=false SUAllowsPackageUpdates=false SUEnableAutomaticChecks=true SUAutomaticallyUpdate=false; do
            value="$(plutil -extract "${key%=*}" raw Mac/Info.plist 2>/dev/null || true)"
            [ "$value" = "${key#*=}" ] || fail "network: ${key%=*} in Mac/Info.plist must be ${key#*=}, and is ${value:-missing}"
        done ;;
    logs)
        # A plain sentence may be logged. Anything that can carry a value may not.
        if grep -nE '\b(print|debugPrint|dump|NSLog|os_log|fputs|puts|printf|vprintf|fatalError|preconditionFailure|assertionFailure|precondition|assert|syslog)\(|\b(Logger|OSLog|OSSignposter)\b|import +(os|OSLog)\b|standardError|standardOutput' "${core[@]}" "${app[@]}" /dev/null |
            grep -vE '\b(print|NSLog|fatalError|preconditionFailure|assertionFailure)\("[^"\\]*"\)[[:space:]]*(\}.*)?$' >&2; then fail "logs: a call that can carry a value from an item"; fi ;;
    red)
        none red "red, or a system style that is drawn in red" '\.red\b|systemRed|\.destructive|onDelete|swipeActions|\.pink\b|systemPink' "${app[@]}"
        local plain=()
        for f in "${app[@]}"; do case "$f" in App/Theme.swift|App/Wallet.swift) ;; *) plain+=("$f") ;; esac; done
        none red "a color of its own; use Theme" '\b(UI|CG)?Color\((\.sRGB, *)?(red|srgbRed|hue|displayP3Red):|#colorLiteral|\b0x[0-9A-Fa-f]{6}\b' "${plain[@]}"
        # Every color of the theme, measured: no hue near red, unless it is almost gray.
        local hex r g b high low hue count=0
        while IFS= read -r hex; do
            r=$((16#${hex:2:2})); g=$((16#${hex:4:2})); b=$((16#${hex:6:2})); count=$((count+1))
            high=$((r > g ? r : g)); high=$((high > b ? high : b)); low=$((r < g ? r : g)); low=$((low < b ? low : b))
            if [ "$r" -lt "$high" ] || [ $(((high-low)*100)) -le $((high*25)) ]; then continue; fi
            hue=$(((g-b)*60/(high-low)))
            if [ "$hue" -lt 25 ] && [ "$hue" -gt -35 ]; then fail "red: $hex in App/Theme.swift is a red"; fi
        done < <(grep -oE '0x[0-9A-Fa-f]{6}' App/Theme.swift)
        [ "$count" -gt 10 ] || fail "red: the colors of the theme were not found" ;;
    dashes)
        none dashes "an em dash" "$(printf '\342\200\224')" "${words[@]}" ;;
    private)
        # A home folder path, and a line that names a co-author or what generated a change. Written in pieces, so this
        # file does not find itself.
        local home='/Us''ers/[a-zA-Z]|/ho''me/[a-zA-Z]' line='co-auth''ored-by|gener''ated with'
        # The maintainer's own words are kept beside the repository, never in it: one extended pattern per line,
        # "any <pattern>" in any case, "exact <pattern>" only as written. Without that file this part is skipped.
        local list any="" exact="" entry maintainer='685217+wilsonmattos@users.noreply.github.com'
        list="$(git rev-parse --git-path info/private-words)"
        if [ -f "$list" ]; then
            while IFS= read -r entry || [ -n "$entry" ]; do
                case "$entry" in
                ''|'#'*) ;;
                'any '*) any="${any:+$any|}${entry#any }" ;;
                'exact '*) exact="${exact:+$exact|}${entry#exact }" ;;
                *) fail "private: a line of $list begins with neither any nor exact" ;;
                esac
            done < "$list"
            [ -n "$any$exact" ] || fail "private: $list holds no words"
        fi
        none private "a home folder path" "$home" "${words[@]}"
        if found i "$line" "${words[@]}"; then fail "private: a co-author or a generator is named"; fi
        if found i "$any" "${words[@]}" || found - "$exact" "${words[@]}"; then fail "private: a word of the private list"; fi
        printf '%s\n' "${tracked[@]}" > "$work/names"
        if found i "$any" "$work/names" || found - "$exact" "$work/names"; then fail "private: the name of a file"; fi
        # Every commit, whoever made it: no home folder path, no line that names what generated it or a tool, and no
        # co-author line of a tool. GitHub adds a co-author line to a squash merge of several authors, and to the maintainer's
        # own commit when he applies a reviewer's suggestion, so a co-author line may name a person, with an address of
        # their own or of users.noreply.github.com. A tool signs with a noreply@ address, or is named by one of the names,
        # addresses and session lines below, which an ordinary sentence never uses. The private words are looked for
        # below, in the maintainer's own messages only.
        git log --format='%h %an %ae%n%B' > "$work/all"
        [ -s "$work/all" ] || fail "private: no commit to look at"
        git log --format='%h%n%B' > "$work/messages"
        local tools='anthro''pic|open''ai|chat''gpt|co''pilot|gem''ini|cur''sor\.(com|sh)|cur''sor[- ]?agent|(^|[^a-z0-9])co''dex([^a-z0-9]|$)'
        tools+='|cla''ude\[b''ot\]|cla''ude\.(ai|com)|cla''ude[ -]code|cla''ude[ -](opus|sonnet|haiku|fable)|(^|[^a-z0-9._%+-])cla''ude@'
        tools+='|ai''der\.chat|^[[:space:]]*ai''der:|amp''code\.com|(^|[^a-z0-9])open''code([^a-z0-9]|$)'
        tools+='|^[[:space:]]*[a-z0-9-]+-sess''ion:[[:space:]]*https?://'
        local made='gener''ated with'
        # A home folder as a path, in its own case: /Home/Index or docs.github.com/en/rest/users/... in a link is no home folder.
        local homes='(^|[^A-Za-z0-9./_-]|file://)(/Us''ers|/ho''me)/[A-Za-z]'
        grep -iE '^[[:space:]]*co-auth''ored-by:' "$work/messages" > "$work/coauthors" || true
        # [bot] only on a co-author line: a sentence may name github-actions[bot].
        local bot='\[b''ot\]'
        if found i "$tools|$bot" "$work/coauthors"; then fail "private: a co-author line of a commit message names a tool"; fi
        { grep -oE '<[^<>]*>' "$work/coauthors" || true; } | { grep -viE '@users\.noreply\.github\.com>$' || true; } > "$work/addresses"
        if found i '<no-?reply([+.][^@>]*)?@' "$work/addresses"; then fail "private: a co-author line of a commit message has the noreply address of a tool"; fi
        if found i "$tools" "$work/messages"; then fail "private: a commit message names a tool"; fi
        if found i "$made" "$work/all"; then fail "private: a commit message names what generated it"; fi
        if found - "$homes" "$work/all"; then fail "private: a commit message names a home folder"; fi
        # The private words only in the maintainer's own messages: a pull request from outside may use any word.
        git log --fixed-strings --author="<$maintainer>" --format='%h %an %ae%n%B' > "$work/log"
        [ -s "$work/log" ] || fail "private: no commit of the maintainer to look at"
        if found i "$any" "$work/log" || found - "$exact" "$work/log"; then fail "private: a commit message"; fi
        if [ ! -f "$list" ]; then echo "ok     private, without the private words: $list is not there, so they were not looked for"; said=1; fi ;;
    library)
        none library "a way into the photo library" 'UIImageWriteToSavedPhotosAlbum|UISaveVideoAtPath|\bPHPhotoLibrary\b|\bPHAsset|performChanges|import +Photos\b' "${core[@]}" "${app[@]}"
        # Only to add to it, for Save Image in the system's share sheet. iOS ends the app without the words for that.
        none library "asks to read the photo library" 'NSPhotoLibrary([^A]|A[^d])' "$plist" "$project" Mac/Info.plist
        grep -q '<key>NSPhotoLibraryAddUsageDescription</key><string>[^<]' "$plist" || fail "library: the words for Save Image are missing, and iOS would end the app"
        # A picture that is asked for as a file lies in the app's own folder.
        none library "a picture on its way in as a file" 'loadFileRepresentation|loadInPlaceFileRepresentation|FileRepresentation\(|asCopy: *true' "${app[@]}" ;;
    reasons)
        # Apple refuses an app that uses one of these without giving a reason in its privacy
        # manifest. The names are from Apple's page about NSPrivacyAccessedAPIType.
        local manifest=App/PrivacyInfo.xcprivacy category pattern uses
        plutil -lint -s "$manifest" || fail "reasons: the manifest is damaged"
        released "${core[@]}" "${app[@]}" > "$work/released"
        grep -q 'class AppModel' "$work/released" || fail "reasons: nothing to look at"
        while read -r category pattern; do
            uses="$(grep -E -- "$pattern" "$work/released" || true)"
            if grep -q "<string>NSPrivacyAccessedAPICategory$category</string>" "$manifest"; then
                [ -n "$uses" ] || fail "reasons: the manifest explains $category, and nothing uses it"
            elif [ -n "$uses" ]; then
                echo "$uses" >&2; fail "reasons: the manifest does not explain $category"
            fi
        done <<'LIST'
FileTimestamp \b(creationDate|modificationDate|fileModificationDate|contentModificationDate|creationDateKey|contentModificationDateKey)\b|\b(f?stat|lstat|fstatat|f?getattrlist|getattrlistat|getattrlistbulk)\(
SystemBootTime \b(systemUptime|mach_absolute_time)\b
DiskSpace \bvolume(Available|Total)Capacity|\b(systemFreeSize|systemSize)\b|\bf?statv?fs\(
ActiveKeyboards \bactiveInputModes\b
UserDefaults \b(UserDefaults|AppStorage)\b
LIST
        ;;
    version)
        local all line each ios mac
        all="$(grep -o 'MARKETING_VERSION = [^;]*' "$project" | sort -u || true)"
        [ "$(printf '%s\n' "$all" | grep -c . || true)" = 1 ] || fail "version: the project names more than one version, or none: $all"
        line="${all#* = }"
        [[ "$line" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version: \"$line\" has not three parts, such as 1.5.0"
        [ "$(grep -c MARKETING_VERSION "$project")" = 2 ] || fail "version: Debug and Release must both name it"
        # Neither app has a number of its own: the version comes from the project, the build number and the commit from the scripts.
        for each in "$plist" Mac/Info.plist; do
            [ "$(plutil -extract CFBundleShortVersionString raw "$each")" = '$(MARKETING_VERSION)' ] &&
                [ "$(plutil -extract CFBundleVersion raw "$each")" = '$(CURRENT_PROJECT_VERSION)' ] &&
                [ "$(plutil -extract TouchSafeCommit raw "$each")" = '$(TOUCHSAFE_COMMIT)' ] || fail "version: $each has a number or a commit of its own"
        done
        none version "the build number in the words of the screens, see Core/AppVersion.swift" 'CFBundleVersion' "${app[@]}"
        [ "$(grep -l CFBundleVersion "${core[@]}" | xargs)" = Core/AppVersion.swift ] || fail "version: only Core/AppVersion.swift reads the build number"
        # Both scripts take the version and the build number from number.sh alone, so one commit gives both apps the same.
        [ "$(grep -c '^\. \./number\.sh$' iOS/archive.sh)" = 1 ] && [ "$(grep -c '^\. \./number\.sh$' Mac/archive.sh)" = 1 ] || fail "version: a script does not take its numbers from number.sh"
        if grep -nE 'rev-list|MARKETING_VERSION = |\$\{version##' iOS/archive.sh Mac/archive.sh >&2; then fail "version: a script makes a number of its own"; fi
        ios="$(bash iOS/archive.sh version)" || fail "version: iOS/archive.sh version failed"
        mac="$(bash Mac/archive.sh version)" || fail "version: Mac/archive.sh version failed"
        [ "$ios" = "$mac" ] || fail "version: the iPhone app would be $ios and the Mac app $mac"
        local shape='^[0-9.]+ [(][0-9]{10}[)] from commit [0-9a-f]{7}$'
        [[ "$ios" =~ $shape ]] && [ "${ios%% *}" = "$line" ] || fail "version: the scripts say \"$ios\"" ;;
    number)
        # The build numbers of number.sh, on a made-up dist folder and a made-up day. The real dist is never written.
        local at="$work/number" got
        try() { TOUCHSAFE_NUMBER_ROOT="$at" TOUCHSAFE_TODAY="$1" bash -c 'set -euo pipefail; . ./number.sh; '"$2" 2>/dev/null; }
        mkdir -p "$at/dist/ios/1.0.109"
        [ "$(try 20261219 'next_number aaa 1.5.0')" = 2026121901 ] || fail "number: the first build of a day is not 01"
        [ "$(try 20261219 'reserve_number aaa 1.5.0 ios')" = 2026121901 ] || fail "number: the first reserved number of a day is not 01"
        [ "$(try 20261219 'reserve_number aaa 1.5.0 mac')" = 2026121901 ] && [ "$(wc -l < "$at/dist/builds.txt" | tr -d ' ')" = 1 ] || fail "number: the Mac app of the same commit does not share the reserved number"
        [ "$(try 20261219 'next_number aaa 1.5.0')" = 2026121901 ] || fail "number: the Mac app of the same commit does not get the same number"
        [ "$(try 20261219 'next_number bbb 1.5.0')" = 2026121902 ] || fail "number: another commit does not get the next serial"
        mkdir -p "$at/dist/mac/1.5.0"; printf 'version  1.5.0\nbuild    2026121907\n' > "$at/dist/mac/1.5.0/about.txt"
        [ "$(try 20261219 'next_number bbb 1.5.0')" = 2026121908 ] || fail "number: a build in dist/mac does not count"
        [ "$(try 20261220 'next_number bbb 1.5.0')" = 2026122001 ] || fail "number: a new day does not start at 01"
        if got="$(try 20261218 'next_number bbb 1.5.0')"; then fail "number: a day before the last build gave $got"; fi
        echo "2026122199 1.5.0 ccc ios 2026-12-21T23:00:00Z" >> "$at/dist/builds.txt"
        if got="$(try 20261221 'next_number ddd 1.5.0')"; then fail "number: a 100th build of one day gave $got"; fi
        if got="$(try 20261221 'reserve_number ddd 1.5.0 ios')"; then fail "number: a 100th build of one day was reserved as $got"; fi
        [ ! -e "$at/dist/.number.lock" ] || fail "number: a refused build left its lock behind"
        [ "$(try 20261222 'echo $((2026122299 < 2147483647))')" = 1 ] || fail "number: a build number does not fit below 2^31"
        [ "$(wc -l < "$at/dist/builds.txt" | tr -d ' ')" = 2 ] || fail "number: a number was written down by something else than reserve_number"
        rm -rf "$at"
        # Signed builds that start at the same moment: six commits at once on one made-up dist folder. Each gets its own number,
        # written down when it is chosen, and no lock is left behind. A lock that a build left when it died is cleared.
        local at2="$work/together" i numbers="" want=""
        mkdir -p "$at2/dist"
        for i in 1 2 3 4 5 6; do
            ( TOUCHSAFE_NUMBER_ROOT="$at2" TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . ./number.sh; reserve_number commit$i 1.5.0 ios" > "$work/together$i" 2>&1 ) &
        done
        wait
        for i in 1 2 3 4 5 6; do numbers+="$(sort "$work"/together[1-6] | sed -n ${i}p) "; want+="202612190$i "; done
        [ "$numbers" = "$want" ] || fail "number: six builds that started together got: $numbers"
        [ "$(wc -l < "$at2/dist/builds.txt" | tr -d ' ')" = 6 ] || fail "number: six builds did not write six lines"
        [ ! -e "$at2/dist/.number.lock" ] || fail "number: a build left its lock behind"
        mkdir "$at2/dist/.number.lock"; touch -t 202001010000 "$at2/dist/.number.lock"
        [ "$(TOUCHSAFE_NUMBER_ROOT="$at2" TOUCHSAFE_TODAY=20261219 bash -c 'set -euo pipefail; . ./number.sh; reserve_number commit7 1.5.0 mac' 2>/dev/null)" = 2026121907 ] || fail "number: a lock left by a dead build is not cleared"
        rm -rf "$at2"
        # Worktrees: a made-up repository with two of them. A number reserved in one is written into the main checkout's one
        # record, never the worktree's own, and the other worktree finds it there.
        local repo="$work/repo" here="$PWD"
        git init -q -b main "$repo" && git -C "$repo" -c user.name=check -c user.email=check@invalid -c commit.gpgsign=false commit -q --allow-empty -m one \
            && git -C "$repo" worktree add -q "$work/one" -b one 2>/dev/null && git -C "$repo" worktree add -q "$work/two" -b two 2>/dev/null || fail "number: the made-up repository could not be made"
        got="$(cd "$work/one" && TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . '$here/number.sh'; reserve_number aaa 1.5.0 ios" 2>/dev/null)"
        [ "$got" = 2026121901 ] && [ -f "$repo/dist/builds.txt" ] && [ ! -e "$work/one/dist/builds.txt" ] || fail "number: a worktree did not write into the main checkout's record ($got)"
        [ "$(cd "$work/two" && TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . '$here/number.sh'; reserve_number aaa 1.5.0 mac" 2>/dev/null)" = 2026121901 ] || fail "number: another worktree does not find the number of the same commit"
        [ "$(cd "$work/two" && TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . '$here/number.sh'; reserve_number bbb 1.5.0 ios" 2>/dev/null)" = 2026121902 ] || fail "number: another worktree took a number that one had taken"
        [ "$(wc -l < "$repo/dist/builds.txt" | tr -d ' ')" = 2 ] && [ ! -e "$work/two/dist/builds.txt" ] || fail "number: the worktrees do not share one record"
        # A record that was left in another worktree counts all the same.
        mkdir -p "$work/two/dist"; echo "2026121905 1.5.0 ccc ios 2026-12-19T12:00:00Z" > "$work/two/dist/builds.txt"
        [ "$(cd "$work/one" && TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . '$here/number.sh'; reserve_number ccc 1.5.0 mac" 2>/dev/null)" = 2026121905 ] || fail "number: a worktree does not find the number of the same commit in another worktree's record"
        [ "$(cd "$work/one" && TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . '$here/number.sh'; reserve_number ddd 1.5.0 ios" 2>/dev/null)" = 2026121906 ] || fail "number: a number in another worktree's record does not count"
        rm -rf "$repo" "$work/one" "$work/two"
        # A lock names the build that holds it. One left by a build that is gone is taken away by one build at a time, so builds
        # that find it together still get different numbers. One whose build still runs is never taken away, however old.
        local at3="$work/stale" gone holder waiter i pids=()
        stop() { local pid; for pid in "$@"; do pkill -P "$pid" 2>/dev/null || true; kill "$pid" 2>/dev/null || true; done; }      # these and the shells they started
        ends() {        # waits at most 30 seconds for these, and fails for one that does not end
            local pid n=0
            for pid in "$@"; do
                while kill -0 "$pid" 2>/dev/null; do
                    n=$((n + 1)); [ "$n" -le 300 ] || { stop "$@"; fail "number: a build waited for good"; }
                    sleep 0.1
                done
                wait "$pid" 2>/dev/null || true
            done
        }
        mkdir -p "$at3/dist/.number.lock"
        bash -c 'exit 0' & gone=$!; wait "$gone"
        echo "$gone" > "$at3/dist/.number.lock/owner"; touch -t 202001010000 "$at3/dist/.number.lock"
        for i in 1 2 3 4; do
            ( TOUCHSAFE_NUMBER_ROOT="$at3" TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . ./number.sh; reserve_number stale$i 1.5.0 ios" > "$work/stale$i" 2>/dev/null ) &
            pids+=($!)
        done
        ends "${pids[@]}"
        [ "$(sort "$work"/stale[1-4] | xargs)" = "2026121901 2026121902 2026121903 2026121904" ] || fail "number: builds that found a lock left by a build that is gone got: $(cat "$work"/stale[1-4] | xargs)"
        [ ! -e "$at3/dist/.number.lock" ] && [ ! -e "$at3/dist/.number.lock.steal" ] || fail "number: taking a lock away left a lock behind"
        mkdir "$at3/dist/.number.lock"; sleep 30 & holder=$!
        echo "$holder" > "$at3/dist/.number.lock/owner"; touch -t 202001010000 "$at3/dist/.number.lock"
        ( TOUCHSAFE_NUMBER_ROOT="$at3" TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . ./number.sh; reserve_number held 1.5.0 ios" > "$work/held" 2>/dev/null ) &
        waiter=$!
        sleep 1
        if [ -s "$work/held" ] || [ "$(cat "$at3/dist/.number.lock/owner" 2>/dev/null)" != "$holder" ]; then
            stop "$holder" "$waiter"; fail "number: an old lock whose build still runs was taken away"
        fi
        kill "$holder"; wait "$holder" 2>/dev/null || true
        ends "$waiter"
        [ "$(cat "$work/held")" = 2026121905 ] || fail "number: a lock whose build has ended was not taken away ($(cat "$work/held"))"
        rm -rf "$at3"
        # The guard of taking a lock away follows the same rule as the lock. One that a build left when it died is taken over by
        # one build at a time, so builds that find it together still get different numbers, and the lock that it guarded goes.
        # One whose build still runs is waited for, however old, and taken once that build has ended.
        local lockd="$at3/dist/.number.lock" guard="$at3/dist/.number.lock.steal"
        reserve() { TOUCHSAFE_NUMBER_ROOT="$at3" TOUCHSAFE_TODAY=20261219 bash -c "set -euo pipefail; . ./number.sh; reserve_number $1 1.5.0 ios" 2>/dev/null; }
        mkdir -p "$lockd" "$guard"
        echo "$gone" > "$lockd/owner"; echo "$gone" > "$guard/owner"; touch -t 202001010000 "$lockd" "$guard"
        pids=()
        for i in 1 2 3; do ( reserve guard$i > "$work/guard$i" ) & pids+=($!); done
        ends "${pids[@]}"
        [ "$(sort "$work"/guard[1-3] | xargs)" = "2026121901 2026121902 2026121903" ] && [ ! -e "$lockd" ] && [ ! -e "$guard" ] || fail "number: builds that found a guard left by a build that died got: $(cat "$work"/guard[1-3] | xargs)"
        mkdir "$lockd" "$guard"; sleep 30 & holder=$!
        echo "$gone" > "$lockd/owner"; echo "$holder" > "$guard/owner"; touch -t 202001010000 "$lockd" "$guard"
        ( reserve held2 > "$work/held2" ) & waiter=$!
        sleep 1
        if [ -s "$work/held2" ] || [ "$(cat "$guard/owner" 2>/dev/null)" != "$holder" ] || [ ! -d "$lockd" ]; then
            stop "$holder" "$waiter"; fail "number: a guard whose build still runs was taken over"
        fi
        kill "$holder"; wait "$holder" 2>/dev/null || true
        ends "$waiter"
        [ "$(cat "$work/held2")" = 2026121904 ] && [ ! -e "$lockd" ] && [ ! -e "$guard" ] || fail "number: a guard whose build has ended was not taken over ($(cat "$work/held2"))"
        # Whatever else is in the lock, such as a .DS_Store that Finder left, goes with it: when a lock of a build that died is
        # taken away, and when a build gives its own back. Neither stops the next build.
        mkdir "$lockd"; echo "$gone" > "$lockd/owner"; touch "$lockd/.DS_Store"; touch -t 202001010000 "$lockd"
        ( reserve store1 > "$work/store1" ) & waiter=$!
        ends "$waiter"
        [ "$(cat "$work/store1")" = 2026121905 ] && [ ! -e "$lockd" ] || fail "number: a .DS_Store in a lock left by a build that died stops the next build ($(cat "$work/store1"))"
        TOUCHSAFE_NUMBER_ROOT="$at3" bash -c 'set -euo pipefail; . ./number.sh; number_lock; lock="$(number_lock_dir)"; touch "$lock/.DS_Store"; number_unlock "$lock"; [ ! -e "$lock" ]' 2>/dev/null \
            || fail "number: a build whose lock holds a .DS_Store does not give it back"
        ( reserve store2 > "$work/store2" ) & waiter=$!
        ends "$waiter"
        [ "$(cat "$work/store2")" = 2026121906 ] || fail "number: a build after a lock that held a .DS_Store got $(cat "$work/store2")"
        rm -rf "$at3"
        # A number that could not be written down is never given out, and its lock goes.
        mkdir -p "$at3/dist/builds.txt"
        if got="$(TOUCHSAFE_NUMBER_ROOT="$at3" TOUCHSAFE_TODAY=20261219 bash -c 'set -euo pipefail; . ./number.sh; reserve_number aaa 1.5.0 ios' 2>/dev/null)" || [ -n "$got" ]; then
            fail "number: a number that could not be written down was given out ($got)"
        fi
        [ ! -e "$at3/dist/.number.lock" ] || fail "number: a build that could not write its number down left its lock behind"
        rm -rf "$at3" ;;
    mac)
        # Builds the Mac app as it would be released, without signing, and looks at it.
        bash Mac/archive.sh unsigned > "$work/mac" 2>&1 || { tail -20 "$work/mac" >&2; fail "mac: the Mac app does not build or breaks a rule"; }
        # Exactly its own container and Keychain group, and nothing else.
        [ "$(plutil -convert json -o - Mac/TouchSafe.entitlements | jq -r '[.. | strings] | unique | join(" ")')" = "CloudDocuments J946N9KNJQ J946N9KNJQ.com.rapidcrush.touchsafe Production iCloud.com.rapidcrush.touchsafe" ] || fail "mac: the rights name something else than TouchSafe's own" ;;
    devices)
        # Upright on the iPhone, every way round on the iPad, and never on a Mac: that gets its own app.
        local setting count
        for setting in 'SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO' 'SUPPORTS_MACCATALYST = NO' 'SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"' 'TARGETED_DEVICE_FAMILY = "1,2"' 'IPHONEOS_DEPLOYMENT_TARGET = 18.0'; do
            count="$(grep -cF "${setting%% =*} = " "$project" || true)"
            [ "$count" = 2 ] && [ "$(grep -cF "$setting;" "$project" || true)" = 2 ] || fail "devices: the project must say $setting for Debug and Release, and nothing else"
        done
        [ "$(plutil -extract UISupportedInterfaceOrientations json -o - "$plist")" = '["UIInterfaceOrientationPortrait"]' ] || fail "devices: the iPhone app must stay upright"
        for setting in Portrait PortraitUpsideDown LandscapeLeft LandscapeRight; do
            case "$(plutil -extract UISupportedInterfaceOrientations~ipad json -o - "$plist")" in
            *"\"UIInterfaceOrientation$setting\""*) ;;
            *) fail "devices: the iPad app must turn to $setting" ;;
            esac
        done
        if grep -q UIRequiresFullScreen "$plist"; then fail "devices: the iPad app must work beside other apps"; fi ;;
    icon)
        # The usual one, the dark one and the one that the system tints.
        local set=App/Assets.xcassets/AppIcon.appiconset name facts names
        names="$(grep -oE '"filename" *: *"[^"]*"' "$set/Contents.json" | sed 's/.*"\([^"]*\)"$/\1/' || true)"
        if [ "$(printf '%s\n' "$names" | grep -c . || true)" != 3 ] || ! grep -q '"dark"' "$set/Contents.json" || ! grep -q '"tinted"' "$set/Contents.json"; then
            fail "icon: a usual, a dark and a tinted picture are needed"
        fi
        while IFS= read -r name; do
            [ -f "$set/$name" ] || fail "icon: $name is missing"
            facts="$(sips -g pixelWidth -g pixelHeight -g hasAlpha "$set/$name")"
            case "$facts" in *"pixelWidth: 1024"*"pixelHeight: 1024"*"hasAlpha: no"*) ;; *) echo "$facts" >&2; fail "icon: $name is not 1024 by 1024 without transparency" ;; esac
        done <<< "$names" ;;
    *) sed -n '2,7s/^# \{0,1\}//p' check.sh >&2; exit 2 ;;
    esac
    if [ -z "$said" ]; then echo "ok     $1"; fi
}
if [ $# = 0 ]; then set -- layers names packages network logs red dashes private library reasons version number devices icon mac ios demo; fi
for word in "$@"; do check "$word"; done
if [ "$waiting" = 1 ]; then exit 3; fi
