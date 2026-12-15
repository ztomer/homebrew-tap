#!/usr/bin/env bash
# Tests for tools/cask_floor.sh: a cask's `depends_on macos:` is held to the floor its
# producer WRITES (CadGoose: cmake/MacOSFloor.cmake).
#
# The network is the one impure seam: `gh` and `fetch_producer_file` are functions here.
# Homebrew's version-to-codename table is asked once, for a version no cask of this tap
# names, so an answer that ignores its argument is red; the gate step itself asks it for
# the floor CadGoose writes.
set -euo pipefail
GOH="${GOH_DIR:-${GOH:-$HOME/.local/share/goh/root}}"
# bash >= 5, never Apple's 3.2 (goh lib/bash5.sh): re-execs under one, or dies naming the fix.
# shellcheck source=/dev/null
. "$GOH/lib/bash5.sh" || exit; goh_bash5 "$@"

# shellcheck source=../cask_floor.sh
. "${BASH_SOURCE[0]%/*}/../cask_floor.sh"

fails=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

expect() {  # expect <name> <needle> <output>
    if [[ "$3" == *"$2"* ]]; then ok "$1"; else
        err "$1: wanted $(printf '%q' "$2"), got: ${3:-(nothing)}"; fails=$((fails + 1))
    fi
}

# The fixture tap: one cask, `thing`, whose producer o/p writes the floor.
HERE="$tmp"
CASK_FLOORS=("thing o/p cmake/F.cmake CG_MACOS_FLOOR")
mkdir "$tmp/Casks"
cask() {  # cask <version> <depends_on line(s)>
    printf 'cask "thing" do\n  version "%s"\n%s\nend\n' "$1" "$2" >"$tmp/Casks/thing.rb"
}
run() {  # run: OUT is what the gate step prints, then its exit status
    local rc=0
    main >"$tmp/out" 2>&1 || rc=$?
    OUT="$(<"$tmp/out")"$'\n'"exit $rc"
}
answer() {  # answer <function> [args...]: OUT is its REPLY, or the status it failed with
    local rc=0
    "$@" 2>/dev/null || rc=$?
    [ "$rc" -eq 0 ] && OUT="[$REPLY]" || OUT="failed $rc"
}

# ── Homebrew is the codename authority ────────────────────────────────────────
answer codename_for 15.0
expect "Homebrew names a version's codename" "[sequoia]" "$OUT"
brew() { echo tahoe; return 1; }
answer codename_for 99.0
expect "a version Homebrew rejects has no codename" "failed 1" "$OUT"
brew() { echo dunno; }
answer codename_for 99.0
expect "a version Homebrew does not know has no codename" "failed 1" "$OUT"
unset -f brew

# ── the producer's file, at the ref the cask ships ────────────────────────────
gh() { printf '%s\n' "$*"; }
answer fetch_producer_file o/p v2.0 cmake/F.cmake
expect "the file is read at the ref asked for" "repos/o/p/contents/cmake/F.cmake?ref=v2.0]" "$OUT"
gh() { echo "gh: Not Found (HTTP 404)" >&2; return 1; }
answer fetch_producer_file o/p v2.0 cmake/F.cmake
expect "a file absent at a ref is 44" "failed 44" "$OUT"
gh() { echo "gh: rate limited (HTTP 403)" >&2; return 4; }
answer fetch_producer_file o/p v2.0 cmake/F.cmake
expect "any other fetch failure is 1" "failed 1" "$OUT"
unset -f gh

# ── the gate step over the fixture tap ────────────────────────────────────────
codename_for() { case "$1" in 26.0) REPLY=tahoe ;; 27.0) REPLY=golden_gate ;; *) return 1 ;; esac; }
fetch_producer_file() {  # the fixture producer has the floor file at v2.0 and on its default branch
    case "$2" in
        v2.0) REPLY="$TAG_FLOOR" ;;
        HEAD) REPLY='set(CG_MACOS_FLOOR "27.0")' ;;
        *)    return 44 ;;
    esac
}
at_26=$'# set(CG_MACOS_FLOOR "27.0")\n  set(CG_MACOS_FLOOR "26.0")  # the floor'
TAG_FLOOR="$at_26"
cask 2.0 '  depends_on macos: :tahoe'
run; expect "a cask at its producer's floor" "exit 0" "$OUT"
TAG_FLOOR='set(CG_MACOS_FLOOR "27.0")'
run; expect "a tag that raises the floor" 'needs exactly `depends_on macos: :golden_gate`, has :tahoe' "$OUT"
expect "a cask off its floor fails the step" "exit 1" "$OUT"
TAG_FLOOR='set(OTHER "26.0")'
run; expect "a tag whose file sets no floor" "sets no CG_MACOS_FLOOR" "$OUT"
TAG_FLOOR='set(CG_MACOS_FLOOR "98.0")'
run; expect "a floor Homebrew cannot name" "no codename for macOS 98.0" "$OUT"
TAG_FLOOR="$at_26"
cask 2.0 ''
run; expect "no depends_on" "has none" "$OUT"
cask 2.0 '  depends_on macos: ">= :tahoe"'
run; expect "the deprecated string form" "needs exactly" "$OUT"
cask 2.0 $'  depends_on macos: :tahoe\n  depends_on macos: :tahoe'
run; expect "two depends_on" "needs exactly" "$OUT"
cask 1.0 '  depends_on macos: :tahoe'
run; expect "a tag older than the floor file reads the default branch" "floor is 27.0 at HEAD" "$OUT"
printf 'cask "thing" do\nend\n' >"$tmp/Casks/thing.rb"
run; expect "a cask with no version" "declares no version" "$OUT"
cask 2.0 '  depends_on macos: :tahoe'
fetch_producer_file() { return 1; }
run; expect "a fetch failure is red, not green" "could not read" "$OUT"
rm "$tmp/Casks/thing.rb"
run; expect "a listed cask that does not exist" $'does not exist\nexit 1' "$OUT"

[ "$fails" -eq 0 ] || { err "cask_floor: $(counted "$fails" test) failed"; exit 1; }
ok "cask_floor: every planted defect went red, the clean fixture stayed green"
