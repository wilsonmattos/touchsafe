#!/bin/bash
# Tests everything in Core on this Mac, without a phone or a simulator.
#   bash test.sh            every test
#   bash test.sh T-71       the tests with that number; fails when there are none
set -euo pipefail
cd "$(dirname "$0")"
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/touchsafe.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
{
    echo 'import Foundation'
    echo '@main enum Main { @MainActor static func main() async {'
    # A test that waits for good must fail, not hang.
    echo '    Thread.detachNewThread { Thread.sleep(forTimeInterval:900); print("FAILED the tests did not finish in 15 minutes"); exit(1) }'
    # Some tests start this program again, because it has to end in the middle of a save.
    echo '    if CommandLine.arguments.dropFirst().first == "--child" { await Child.run(Array(CommandLine.arguments.dropFirst(2))) }'
    for f in Tests/*Tests.swift; do echo "    await $(basename "$f" .swift).run()"; done
    echo '    print("\(Checks.passed) passed, \(Checks.failed) failed")'
    echo '    exit(Checks.failed == 0 && Checks.passed > 0 ? 0 : 1)'
    echo '} }'
} > "$work/Main.swift"
# -disable-sandbox only lets the compiler expand macros inside another sandbox. Optimized, as the app is built: the edge
# search of the camera reads every pixel of a picture many times, and without it the scan tests took twice as long. Nothing
# here uses assert, which an optimized build leaves out; DEBUG and TESTING stay set.
xcrun -sdk macosx swiftc -O -wmo -num-threads 8 -swift-version 5 -parse-as-library -disable-sandbox -D DEBUG -D TESTING -target "$(uname -m)-apple-macos15.0" \
    Core/*.swift Tests/*.swift "$work/Main.swift" -o "$work/touchsafe-check"
# A home folder of its own, so no test can reach a real vault or iCloud folder.
# Settings stay in memory: see UserDefaults in Tests/Support.swift.
CFFIXED_USER_HOME="$work/home" "$work/touchsafe-check" "$@"
