# The version and the build number of TouchSafe, for iOS/archive.sh and Mac/archive.sh. Sourced by them, not run.
#
# The version is MARKETING_VERSION in iOS/TouchSafe.xcodeproj, three parts such as 1.5.0, set by hand in Debug and
# Release. It changes only when the owner says so.
#
# The build number is the day of the build on this Mac, in New York time, and a serial of two digits: YYYYMMDDNN,
# such as 2026121902 for the second signed build of 2026-12-19. The serial starts at 01 each day and stops at 99.
# Apple compares CFBundleVersion as a number, so it has to rise with every build that is sent; 2026121902 is far
# below 2^31 (2147483647), the largest number Apple's tools take, and so is every number until the year 21474.
#
# Only signed builds take a number, and each is written into dist/builds.txt of the main checkout at the moment it is
# chosen, under a lock, so builds that start together get different numbers and no worktree misses another's (reserve_number):
#   <number> <version> <commit> <app> <time>
# A number is never taken twice, with one exception: the iPhone and iPad app and the Mac app built from one commit
# share it, so the second script finds the number of the first one there. The numbers that exist are read from that
# record and from the builds in dist/ios and dist/mac, of this worktree, the main checkout and every other worktree
# (a record or a build left in a worktree still counts), and the last build that was sent to App Store Connect before
# this scheme (109) is the floor. A new number must be higher than all of them.
# A build that fails after it took its number keeps it, and so does its next try: a gap is fine, a number used twice is not.
#
# Trial builds without a signature take the number of commits instead, and are never written down.

number_floor=109                                # the last build App Store Connect had before the day numbers
number_zone="${TOUCHSAFE_NUMBER_ZONE:-America/New_York}"
number_root="${TOUCHSAFE_NUMBER_ROOT:-}"        # tests: one folder in place of the worktree and the main checkout

number_fail() { echo "FAILED $1" >&2; exit 1; }

# The dist folders to look in, once each: this checkout's, the main checkout's and every other worktree's, so a record or
# a build that was left in a worktree still counts. Fails when git cannot say where they are: a folder that is missed
# could hold a number.
number_places() {
    if [ -n "$number_root" ]; then echo "$number_root/dist"; return; fi
    local main trees tree
    main="$(number_main)" || number_fail "the main checkout of this project could not be found."
    trees="$(git worktree list --porcelain)" || number_fail "git could not list the worktrees of this project."
    {
        echo "$(pwd -P)/dist"
        echo "$main/dist"
        while IFS= read -r tree; do
            if [ -d "$tree" ]; then (cd "$tree" && echo "$(pwd -P)/dist"); fi
        done < <(printf '%s\n' "$trees" | sed -n 's/^worktree //p')
    } | awk '!seen[$0]++'
}
# One record for every checkout: the main checkout's, where the lock is too, so no worktree misses another's numbers.
number_main() {
    local common
    common="$(git rev-parse --path-format=absolute --git-common-dir)" || return 1
    cd "$(dirname "$common")" && pwd -P
}
number_record() {
    if [ -n "$number_root" ]; then echo "$number_root/dist/builds.txt"; return; fi
    local main
    main="$(number_main)" || number_fail "the main checkout of this project could not be found."
    echo "$main/dist/builds.txt"
}

# project_version [commit]: the version as the project says it, at that commit or in the files as they are.
project_version() {
    local line
    if [ -n "${1:-}" ]; then line="$(git show "$1:iOS/TouchSafe.xcodeproj/project.pbxproj" | grep -o 'MARKETING_VERSION = [^;]*' | sort -u)"
    else line="$(grep -o 'MARKETING_VERSION = [^;]*' iOS/TouchSafe.xcodeproj/project.pbxproj | sort -u)"; fi
    [ "$(printf '%s\n' "$line" | grep -c . || true)" = 1 ] || number_fail "the project names more than one version, or none: $line"
    line="${line#* = }"
    [[ "$line" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || number_fail "\"$line\" is not a version. The project must say three parts, such as 1.5.0."
    echo "$line"
}

# Every build number that exists: in the record, in the about.txt of each build, and in the names of older builds
# (dist/ios/1.0.109 was build 109). One per line. Fails when the folders to look in cannot be found.
known_numbers() {
    local places place each name
    places="$(number_places)" || return 1
    echo "$number_floor"
    while IFS= read -r place; do
        if [ -f "$place/builds.txt" ]; then awk '$1 ~ /^[0-9]+$/ { print $1 }' "$place/builds.txt"; fi
        for each in "$place"/ios/* "$place"/mac/*; do
            [ -d "$each" ] || continue
            [ -f "$each/about.txt" ] && sed -n 's/^build  *\([0-9][0-9]*\)$/\1/p' "$each/about.txt"
            name="$(basename "$each")"
            if [[ "$name" =~ ^[0-9]+\.[0-9]+\.([0-9]+)$ ]]; then echo "${BASH_REMATCH[1]}"; fi
            if [[ "$name" =~ ^[0-9]+\.[0-9]+\.[0-9]+-([0-9]+)$ ]]; then echo "${BASH_REMATCH[1]}"; fi
        done
    done <<< "$places"
    return 0
}

# recorded_number <commit> <version>: the number that a signed build of this commit and version took already.
# Fails when the folders to look in cannot be found.
recorded_number() {
    local places place
    places="$(number_places)" || return 1
    while IFS= read -r place; do
        if [ -f "$place/builds.txt" ]; then awk -v c="$1" -v v="$2" '$3 == c && $2 == v { print $1; exit }' "$place/builds.txt"; fi
    done <<< "$places" | awk 'NR == 1'
}

# pick_number: the number that a new signed build would take now. Reads only.
pick_number() {
    local found today all highest serial
    today="${TOUCHSAFE_TODAY:-$(TZ="$number_zone" date +%Y%m%d)}"
    [[ "$today" =~ ^[0-9]{8}$ ]] || number_fail "\"$today\" is not a day."
    all="$(known_numbers)" || number_fail "the build numbers that exist could not be read."
    highest="$(printf '%s\n' "$all" | sort -n | tail -1)"
    serial="$(printf '%s\n' "$all" | awk -v d="$today" 'length($1) == 10 && substr($1,1,8) == d { n = substr($1,9,2)+0; if (n > m) m = n } END { print m+1 }')"
    [ "$serial" -le 99 ] || number_fail "99 builds were made on $today already. The next one has to wait for tomorrow."
    found="$today$(printf '%02d' "$serial")"
    [ "$found" -gt "$highest" ] || number_fail "the next build number $found is not higher than $highest, which exists already. Check the clock of this Mac."
    echo "$found"
}

# next_number <commit> <version>: the number of the next signed build of this commit, for `version` and for checks.
# Writes nothing, so two at the same moment can say the same; a signed build takes its number with reserve_number.
next_number() {
    local found
    found="$(recorded_number "$1" "$2")" || return 1
    if [ -n "$found" ]; then echo "$found"; return; fi
    pick_number
}

# One lock for every checkout of this project on this Mac, beside the one record. It is held only while a number is
# chosen and written down, a moment. Its file `owner` names the shell that holds it. A lock is taken from a build only
# when that shell is gone and the lock is older than two minutes. Builds that find such a lock take it away one at a
# time, under a second lock, the guard, and look at it once more there, so none takes away a lock that another has just
# made. The guard names its owner too and follows the same rule: one that a shell left when it died is taken over, by one
# shell at a time, and one whose shell still runs is waited for. A lock or a guard goes with everything that is in it, such
# as a .DS_Store that Finder left there.
number_lock_dir() {
    local record
    record="$(number_record)" || return 1
    echo "$(dirname "$record")/.number.lock"
}
number_limit=120        # seconds: a younger lock or guard is never taken, whoever made it
# How a folder is now: "<inode> <second it last changed>". Empty when it is not there.
number_seen() { stat -f '%i %m' "$1" 2>/dev/null || true; }
# number_dead <folder> <seen>: whether the folder, as it was seen, was left by a shell that is gone: older than the limit,
# and its owner does not run. One without an owner was left between making it and naming the owner.
number_dead() {
    local owner
    [ -n "$2" ] && [ $(( $(date +%s) - ${2#* } )) -gt "$number_limit" ] || return 1
    owner="$(cat "$1/owner" 2>/dev/null || true)"
    if [[ "$owner" =~ ^[0-9]+$ ]] && kill -0 "$owner" 2>/dev/null; then return 1; fi
    return 0
}
# Whether a lock was left by a build that is gone.
number_stale() { number_dead "$1" "$(number_seen "$1")"; }
# Takes away the lock or the guard with all that is in it. Only those two, so nothing else is ever erased by this.
number_clear() {
    case "$1" in
    */.number.lock|*/.number.lock.steal) rm -rf -- "$1" ;;
    *) number_fail "$1 is not a lock of the build numbers." ;;
    esac
}
# Makes the guard, or takes over one that a shell left when it died. Says whether this shell holds it now. A dead guard is
# taken over in place, never taken away and made again, so no third shell can make a new one in between. Taking it over is
# one step for one shell: a folder inside it, named after the guard as it was seen, can be made only once, and making it
# changes the guard, so a shell that looks after that finds a guard that is not old. Then the guard is looked at again: when
# it is another folder than the one that was seen, a new guard of a shell that runs, it is left to that shell.
number_guard() {
    local guard="$1" me="${BASHPID:-$$}" seen claim
    if mkdir "$guard" 2>/dev/null; then
        if echo "$me" > "$guard/owner"; then return 0; fi
        number_clear "$guard"
        number_fail "$guard could not name this build as its owner."
    fi
    seen="$(number_seen "$guard")"
    number_dead "$guard" "$seen" || return 1
    claim="$guard/taken-${seen%% *}-${seen#* }"
    mkdir "$claim" 2>/dev/null || return 1
    if [ "$(number_seen "$guard" | cut -d' ' -f1)" != "${seen%% *}" ]; then
        rmdir "$claim" 2>/dev/null || true
        return 1
    fi
    echo "$me" > "$guard/owner.$me" && mv -f "$guard/owner.$me" "$guard/owner" || number_fail "$guard could not name this build as its owner."
}
# Takes away a lock that was left by a build that is gone. Says whether it did.
number_steal() {
    local lock="$1" guard="$1.steal" taken=1
    number_stale "$lock" || return 1
    number_guard "$guard" || return 1
    if number_stale "$lock"; then number_clear "$lock" && taken=0; fi
    number_clear "$guard" || number_fail "$guard could not be removed."
    return "$taken"
}
number_lock() {
    local lock waited=0 owner="${BASHPID:-$$}"
    lock="$(number_lock_dir)" || number_fail "the lock of the build numbers could not be found."
    mkdir -p "$(dirname "$lock")"
    until mkdir "$lock" 2>/dev/null; do
        if number_steal "$lock"; then continue; fi
        waited=$((waited + 1))
        [ "$waited" -le 600 ] || number_fail "another build has held $lock for a minute. If no build is running, remove that folder."
        sleep 0.1
    done
    if ! echo "$owner" > "$lock/owner"; then
        number_clear "$lock" || true
        number_fail "$lock could not name this build as its owner."
    fi
}
# Only a lock that this shell holds, with everything in it.
number_unlock() {
    [ "$(cat "$1/owner" 2>/dev/null || true)" = "${BASHPID:-$$}" ] || return 0
    number_clear "$1" || true
}

# reserve_number <commit> <version> <app>: the number of a signed build of this commit, written down at once. Choosing and
# writing down are one step under the lock. The Mac app and the iPhone app of one commit find the first one's number there.
# Prints a number only when it is written down.
reserve_number() {
    (
        local found record lock
        number_lock
        lock="$(number_lock_dir)" || exit 1
        trap 'number_unlock "$lock"' EXIT
        found="$(recorded_number "$1" "$2")" || exit 1
        if [ -z "$found" ]; then
            found="$(pick_number)" || exit 1
            record="$(number_record)" || exit 1
            echo "$found $2 $1 $3 $(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$record" || number_fail "the build number $found could not be written into $record."
        fi
        echo "$found"
    )
}

# A trial build without a signature: the number of commits, never written down.
trial_number() { git rev-list --count "${1:-HEAD}"; }
