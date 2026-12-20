#!/bin/bash
# Random runs of several devices, see Tests/Simulation.swift. Built for speed, on all cores.
#   bash random.sh 100000 [first seed]   that many runs. Prints each failing seed
#   bash random.sh --seed 4711           one run again, with every step, as short as it still fails
#   bash random.sh --wrong [runs] [first seed]
#                                        puts each wrong rule of Tests/wrong-rules.txt into a copy of Core
#                                        and fails when the random runs do not notice one of them
#   CORES=9 bash random.sh …             leaves the other cores to whatever else is running
set -euo pipefail
cd "$(dirname "$0")"
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/touchsafe-random.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
cat > "$work/Main.swift" <<'SWIFT'
import Foundation
struct Failed: Error { let message: String }
@MainActor func test(_ name: String,_ body: @MainActor () async throws -> Void) async {}
func expect(_ ok: Bool,_ message: String) throws {}
@main enum Main { static func main() {
    let words = CommandLine.arguments
    if words[1] == "--seed" { Many.explain(UInt64(words[2])!); return }
    let runs = UInt64(words[1])!, first = words.count > 2 ? UInt64(words[2])! : 1, enough = words.count > 3 ? Int(words[3])! : 200
    let found = Many.run(first..<first+runs,enough:enough)
    for (seed,wrong) in found.wrong { print("FAILED seed \(seed): \(wrong.check): \(wrong.message)") }
    if enough > 1 { for (name,n) in found.counts.all.sorted(by:{ $0.key < $1.key }) { print(String(repeating:" ",count:max(0,10-"\(n)".count))+"\(n)  \(name)") } }
    print("\(found.runs) runs, \(found.steps) steps, seeds \(first) to \(first+runs-1), \(found.wrong.count) failed")
    exit(found.wrong.isEmpty ? 0 : 1)
} }
SWIFT
build() {       # build <folder with Core> <program>
    xcrun -sdk macosx swiftc -swift-version 5 -parse-as-library -disable-sandbox -O -wmo -D TESTING -target "$(uname -m)-apple-macos15.0" \
        "$1"/Core/*.swift \
        Tests/{Reference,Simulation,RandomTests}.swift "$work/Main.swift" -o "$2"
}
if [ "${1:-}" != --wrong ]; then
    build . "$work/random"
    CFFIXED_USER_HOME="$work/home" "$work/random" "${@:-1000}"
    exit
fi

# Each wrong rule: a line "# name", "file <path>", the old text after "<", the new one after ">".
runs="${2:-20000}"; first="${3:-1}"; names=(); jobs=()
name=""; file=""; old=""; new=""
put() {
    if [ -z "$name" ]; then return; fi
    local at="$work/wrong-${#names[@]}" text
    mkdir -p "$at"; cp -R Core "$at/"
    text="$(cat "$at/$file")"
    local rest="${text#*"$old"}"
    if [ -z "$old" ] || [ "$rest" = "$text" ] || [ "${rest#*"$old"}" != "$rest" ]; then echo "FAILED $name: the text to change is not there exactly once" >&2; exit 1; fi
    printf '%s\n' "${text%%"$old"*}$new$rest" > "$at/$file"
    names+=("$name"); old=""; new=""
}
while IFS= read -r line; do
    case "$line" in
    "# "*) put; name="${line#\# }" ;;
    "file "*) file="${line#file }" ;;
    "<"*) old="$old${old:+$'\n'}${line#<}" ;;
    ">"*) new="$new${new:+$'\n'}${line#>}" ;;
    esac
done < Tests/wrong-rules.txt
put
for i in "${!names[@]}"; do
    while [ "$(jobs -rp | wc -l)" -ge "${CORES:-99}" ]; do sleep 0.2; done
    build "$work/wrong-$i" "$work/wrong-$i/random" 2> "$work/wrong-$i/log" & jobs+=($!)
done
for i in "${!names[@]}"; do wait "${jobs[$i]}" || { cat "$work/wrong-$i/log" >&2; echo "FAILED ${names[$i]}: does not build" >&2; exit 1; }; done
# The right rules first. Where they fail on these seeds, a wrong one that fails too proves nothing.
build . "$work/right"
if ! said="$(CFFIXED_USER_HOME="$work/home" "$work/right" "$runs" "$first" 1)"; then echo "FAILED the right rules: ${said%%$'\n'*}" >&2; exit 1; fi
missed=0
for i in "${!names[@]}"; do
    if said="$(CFFIXED_USER_HOME="$work/home" "$work/wrong-$i/random" "$runs" "$first" 1)"; then echo "MISSED ${names[$i]} in $runs runs"; missed=1
    else echo "caught ${names[$i]}"; echo "       ${said%%$'\n'*}"; fi
done
exit "$missed"
