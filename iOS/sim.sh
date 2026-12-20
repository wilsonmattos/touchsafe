#!/bin/bash
# Runs the iPhone and iPad app with made-up cards in the simulator, without its window.
#   bash iOS/sim.sh build
#   bash iOS/sim.sh shot <scenario> <screen> [dark] [big] [touch] [camera] [pin] [reveal] [removed] [pad] [kind=K] [icloud=S] [wait=N]
#                                           big: the largest text. touch: with Touch ID. pad: on the iPad
#   bash iOS/sim.sh test [pad] [testName…]  real touches, from iOS/UITests. Without a name: all of them
#   bash iOS/sim.sh start <scenario> <screen> [pad]     leave it running
#   bash iOS/sim.sh ready [pad]             is it running?
#   bash iOS/sim.sh traces [pad]            looks for a picture or a decrypted file in the folders of the app
#   bash iOS/sim.sh stop                    ends only the simulators that this script started
#   bash iOS/sim.sh pass                    build, one picture, stop
# Scenarios and screens are in Core/DemoServices.swift. Pictures go to .build/shots
# and .build/taps. A picture proves nothing until somebody has looked at it.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
id=com.rapidcrush.touchsafe
dir=.build/sim                  # what this script built and started
shots=.build/shots
taps=.build/taps
app="$dir/Build/Products/Debug-iphonesimulator/TouchSafe.app"
mkdir -p "$dir" "$shots" "$taps"
fail() { echo "FAILED $1" >&2; exit 1; }
usage() { sed -n '2,15s/^# \{0,1\}//p' iOS/sim.sh >&2; exit 2; }
kind=phone; model="iPhone Air"
for word in "$@"; do if [ "$word" = pad ]; then kind=pad; model="iPad Air 13-inch (M4)"; fi; done

# One at a time on each device: two pictures at once would show each other's app.
# The build has a lock of its own and must not wait for a device, or two runs wait for each other.
if [ -z "${TOUCHSAFE_BUILDS:-}" ] && [ "${1:-}" != build ] && [ "${TOUCHSAFE_SIM_TURN:-}" != "$kind" ]; then
    status=0
    TOUCHSAFE_SIM_TURN=$kind lockf -k -t 1800 "${TMPDIR:-/tmp}/touchsafe-family-sim-$kind.lock" bash iOS/sim.sh "$@" || status=$?
    if [ "$status" = 75 ]; then fail "another run of sim.sh did not finish in 30 minutes"; fi
    exit "$status"
fi

# Never use old code. -disable-sandbox only lets the compiler expand macros inside another sandbox.
compile() {
    if ! xcodebuild build-for-testing -project iOS/TouchSafe.xcodeproj -scheme TouchSafe -configuration Debug -sdk iphonesimulator \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath "$dir" CODE_SIGNING_ALLOWED=NO ARCHS=arm64 \
        OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox' > "$dir/build.log" 2>&1; then
        grep -E 'error:|BUILD FAILED' "$dir/build.log" | sort -u | head -20 >&2 || true
        fail "build: the whole log is in $dir/build.log"
    fi
    touch "$dir/built"
    echo "ok     build"
}
stale() { [ ! -d "$app" ] || [ ! -f "$dir/built" ] ||
    [ -n "$(find App Core iOS/Config iOS/UITests iOS/TouchSafe.xcodeproj -type f -newer "$dir/built" ! -path '*/xcuserdata/*' ! -name .DS_Store | head -1)" ]; }
fresh() {           # both devices share one build, so the second one waits for it
    if [ "${TOUCHSAFE_BUILDS:-}" = 1 ]; then if stale || [ "${1:-}" = always ]; then compile; fi; return; fi
    TOUCHSAFE_BUILDS=1 lockf -k -t 900 "${TMPDIR:-/tmp}/touchsafe-family-build.lock" bash iOS/sim.sh compile ${1:+"$1"} || fail "build"
}
find_device() {     # sets $device
    device="$(xcrun simctl list devices available | awk -v name="$model" '
        { line = $0; sub(/^ +/,"",line) }
        index(line,name " (") == 1 && match(line,/[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+/) { print substr(line,RSTART,RLENGTH); exit }')"
    [ -n "$device" ] || fail "no simulator is called $model"
}
# The whole answer is read before searching: grep -q would break the pipe.
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
booted() { has "$(xcrun simctl list devices booted)" "$1"; }
running() { has "$(xcrun simctl spawn "$1" launchctl list 2>/dev/null || true)" "UIKitApplication:$id["; }
boot() {
    if ! booted "$device"; then
        xcrun simctl boot "$device" || fail "the simulator did not start"
        echo "$device" >> "$dir/started"
    fi
    xcrun simctl bootstatus "$device" > "$dir/boot-$kind.log" 2>&1 || fail "the simulator did not finish starting"
}
launch() {          # launch <scenario> <screen> [more launch arguments]
    grep -qE "case .*\b$1\b" Core/DemoServices.swift || fail "no scenario is called $1"
    grep -qE "case .*\b$2\b" Core/DemoServices.swift || fail "no screen is called $2"
    local arguments=(-demo "$1" -screen "$2")
    arguments+=("${@:3}")
    # Every start is a first start, so no picture depends on the one before it.
    xcrun simctl uninstall "$device" "$id"
    xcrun simctl install "$device" "$app"
    xcrun simctl launch --terminate-running-process "$device" "$id" "${arguments[@]}" > "$dir/launch-$kind.log" 2>&1 ||
        { cat "$dir/launch-$kind.log" >&2; fail "the app did not start"; }
}
picture() {         # picture <name>
    local file="$shots/$1.png"
    rm -f "$file"
    running "$device" || fail "the app is not running, so there is nothing to see"
    # In the shape of the screen: the simulator leaves a black speck in the corner that a phone does not have.
    xcrun simctl io "$device" screenshot --type=png --mask=alpha "$file" > "$dir/picture-$kind.log" 2>&1 || { cat "$dir/picture-$kind.log" >&2; fail "no picture"; }
    [ -s "$file" ] || fail "the picture is empty"
    echo "$file"
}
usual_look() {      # also after a failure
    trap - EXIT
    xcrun simctl ui "$device" appearance light || true
    xcrun simctl ui "$device" content_size large || true
    xcrun simctl status_bar "$device" clear || true
}
shot() {
    [ $# -ge 2 ] || usage
    local scenario="$1" screen="$2" name="$1-$2" wait=3 look=light size=large more=() word
    shift 2
    for word in "$@"; do
        case "$word" in
        dark) look=dark ;;
        big) size=accessibility-extra-extra-extra-large ;;
        touch) more+=(-touch YES) ;;
        camera) more+=(-camera YES) ;;
        pin) more+=(-pin YES) ;;                    # an Access PIN is set
        reveal) more+=(-reveal 8) ;;                # the PIN or Social Security number of the page shown, 8 seconds left
        removed) more+=(-removedHere YES) ;;        # this device was removed on another one and erased itself, see AppModel.eraseRemoved
        icloud=*) more+=(-icloud "${word#icloud=}" -cloudOffered YES); name+="-${word#icloud=}"; continue ;;
        pad) ;;
        kind=*) more+=(-kind "${word#kind=}"); name+="-${word#kind=}"; continue ;;
        wait=*) wait="${word#wait=}"; continue ;;
        *) usage ;;
        esac
        name+="-$word"
    done
    case "$wait" in ''|*[!0-9]*) usage ;; esac
    fresh; find_device; boot
    trap usual_look EXIT
    xcrun simctl ui "$device" appearance "$look"
    xcrun simctl ui "$device" content_size "$size"
    xcrun simctl status_bar "$device" override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3
    launch "$scenario" "$screen" ${more[@]+"${more[@]}"}
    sleep "$wait"
    picture "$name"
    usual_look
}
# A made-up picture where the system's file browser finds it, under On My iPhone.
offer_file() {
    local place
    place="$(xcrun simctl get_app_container "$device" com.apple.DocumentsApp groups 2>/dev/null | awk '$1 == "group.com.apple.FileProvider.LocalStorage" { sub(/^[^ \t]+[ \t]+/,""); print }')"
    [ -n "$place" ] || { echo "note   the file browser of this simulator has no folder yet"; return; }
    mkdir -p "$place/File Provider Storage"
    cp App/Assets.xcassets/AppIcon.appiconset/AppIcon.png "$place/File Provider Storage/Demo card.png"
}
run_tests() {
    local only=() each status=0 class=Taps out="$PWD/$taps/$kind" tests
    [ "$kind" = phone ] || class=Pad
    for each in "$@"; do if [ "$each" != pad ]; then only+=("-only-testing:UITests/$class/$each"); fi; done
    [ ${#only[@]} -gt 0 ] || only=("-only-testing:UITests/$class")
    fresh; find_device; boot; usual_look; offer_file
    rm -rf "$out"; mkdir -p "$out/raw"
    tests="$(ls "$dir"/Build/Products/*.xctestrun | head -1)"
    xcodebuild test-without-building -xctestrun "$tests" -destination "id=$device" -resultBundlePath "$out/result.xcresult" \
        -parallel-testing-enabled NO "${only[@]}" > "$out/log" 2>&1 || status=$?
    grep -E "error:|Test Case.*(passed|failed)|NOTE|\*\* " "$out/log" | sort -u | head -150 || true
    xcrun xcresulttool export attachments --path "$out/result.xcresult" --output-path "$out/raw" > /dev/null 2>&1 || true
    # Each picture gets the name of its test.
    if [ -f "$out/raw/manifest.json" ]; then
        plutil -convert json -o - "$out/raw/manifest.json" | /usr/bin/osascript -l JavaScript -e '
            ObjC.import("Foundation")
            const text = $.NSString.alloc.initWithDataEncoding($.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile,4).js
            JSON.parse(text).flatMap(t => t.attachments.filter(a => a.exportedFileName.endsWith(".png")).map(a =>
                a.exportedFileName+"\t"+t.testIdentifier.replace(/.*\/|\(\)/g,"")+"-"+a.suggestedHumanReadableName.replace(/_0_.*/,"")+".png")).join("\n")' |
        while IFS=$'\t' read -r from to; do mv "$out/raw/$from" "$out/$to"; done
    fi
    grep -qE "Executed [1-9][0-9]* test" "$out/log" || fail "test: nothing ran. The log is $out/log"
    [ "$status" = 0 ] || fail "test: the log is $out/log, the pictures are beside it"
    echo "ok     test"
}
# The first bytes of every file the app has written, against those of the usual picture kinds.
traces() {
    local place file head found=0 count=0
    find_device
    booted "$device" || fail "traces: the simulator is not running"
    place="$(xcrun simctl get_app_container "$device" "$id" data)" || fail "traces: the app is not installed"
    while IFS= read -r -d '' file; do
        count=$((count+1))
        head="$(head -c 12 "$file" | xxd -p | tr -d '\n')"
        case "$head" in
        ffd8ff*|89504e47*|47494638*|49492a00*|4d4d002a*|52494646????????57454250*|????????66747970*) echo "$file" >&2; found=1 ;;
        25504446*|504b0304*) echo "$file" >&2; found=1 ;;          # a PDF or a document in a zip, such as a file shown or shared
        esac
    done < <(find "$place" -type f ! -path '*/SplashBoard/*' -print0)
    [ "$count" -gt 0 ] || fail "traces: the app has no files at all, so nothing was looked at"
    # The words of the demo file, wherever they would lie in the clear
    if grep -rlaF "TouchSafe demo file" "$place" --exclude-dir=SplashBoard >&2; then found=1; fi
    [ "$found" = 0 ] || fail "traces: a picture or a decrypted file lies in the app's folders"
    echo "ok     traces ($count files looked at)"
}
stop() {
    local each
    if [ ! -f "$dir/started" ]; then echo "ok     nothing to stop"; return; fi
    while IFS= read -r each; do
        if booted "$each"; then xcrun simctl shutdown "$each"; fi
    done < "$dir/started"
    rm -f "$dir/started"
    echo "ok     stop"
}

word="${1:-}"
if [ $# -gt 0 ]; then shift; fi
case "$word" in
compile) fresh "$@" ;;          # only from fresh
build) fresh always ;;
shot) shot "$@" ;;
test) run_tests "$@" ;;
start)
    [ $# -ge 2 ] || usage
    fresh; find_device; boot; launch "$1" "$2"
    echo "ok     start" ;;
ready)
    find_device
    booted "$device" && running "$device" || fail "ready: the app is not running"
    echo "ok     ready" ;;
traces) traces ;;
stop) stop ;;
pass) fresh always; shot full list; stop ;;
*) usage ;;
esac
