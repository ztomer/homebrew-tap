#!/usr/bin/env bash
# A cask's `depends_on macos:` is held to the floor its producer WRITES.
#
# WHY THIS EXISTS. CadGoose's minimum macOS is written once, in its
# cmake/MacOSFloor.cmake, and its own check (tools/check_macos_floor.py) holds the
# built bundle to it. The cask that installs that bundle lives HERE, so the clause
# holding the cask's `depends_on macos:` to the same floor lives here too. It used to be
# checked against a second copy of the cask inside CadGoose, which had drifted: version
# 0.5.3, a placeholder sha, six `brew style` offenses. A check on a copy is a check on
# nothing.
#
# The floor is read AT THE TAG THE CASK SHIPS (`v<version>`): the cask describes that
# release, not the producer's main. A tag that predates the floor file (CadGoose v1.81
# predates it) reads the default branch instead, and says so. A fetch that fails for
# any other reason is red: a gate that cannot see the floor must not report it held.
#
# Homebrew maps version to codename (26 -> :tahoe), not a table here: a hand table is
# the same drift in a third file. `brew` is already a hard requirement of this gate
# (tools/brew_style.sh).
#
# Sourced by tools/tests/test_cask_floor.sh, which replaces `fetch_producer_file` (the
# network) and `codename_for` with fixtures; run for real otherwise.
set -euo pipefail
GOH="${GOH_DIR:-${GOH:-$HOME/.local/share/goh/root}}"
# bash >= 5, never Apple's 3.2 (goh lib/bash5.sh): re-execs under one, or dies naming the fix.
# shellcheck source=/dev/null
. "$GOH/lib/bash5.sh" || exit; goh_bash5 "$@"

HERE="${BASH_SOURCE[0]%/*}/.."
# shellcheck source=/dev/null
. "$GOH/tui/lib.sh"

# Each function below leaves its answer in REPLY, so none costs a subshell.

# One row per cask whose producer writes a floor: cask, repo, path, cmake variable.
CASK_FLOORS=(
    "cadgoose ztomer/CadGoose cmake/MacOSFloor.cmake CG_MACOS_FLOOR"
)

# The text of <path> at <ref> of GitHub repo <repo>. Exit 44 when the file is absent
# there (a 404), 1 on any other failure.
fetch_producer_file() {
    local repo="$1" ref="$2" path="$3" errf rc=0 why
    errf="$(mktemp)"
    REPLY="$(gh api -H "Accept: application/vnd.github.raw" \
        "repos/$repo/contents/$path?ref=$ref" </dev/null 2>"$errf")" || rc=$?
    why="$(<"$errf")"
    rm -f "$errf"
    [ "$rc" -ne 0 ] || return 0
    [[ "$why" != *"HTTP 404"* ]] || return 44
    printf '%s\n' "$why" >&2
    return 1
}

# The floor a cmake file sets: `set(<var> "26.0")` -> 26.0. Non-zero when absent.
floor_from_cmake() {
    local text="$1" var="$2"
    [[ $'\n'"$text" =~ $'\n'[[:blank:]]*set\("$var"[[:space:]]+\"([0-9]+(\.[0-9]+)*)\"\) ]] || return 1
    REPLY="${BASH_REMATCH[1]}"
}

# Homebrew's symbol for a macOS version: 26.0 -> tahoe. Non-zero when it has none.
codename_for() {
    REPLY="$(brew ruby -e 'puts MacOSVersion.new(ARGV[0]).to_sym' "$1" </dev/null 2>/dev/null)" \
        || return 1
    [[ "$REPLY" =~ ^[a-z_]+$ && "$REPLY" != dunno ]]
}

# What is wrong with a cask's macOS requirement, given the codename it must name; empty
# when nothing is. Exactly one `depends_on macos: :<codename>`: a bare symbol is a
# minimum in Homebrew, and the ">= :name" string form is deprecated.
cask_floor_problems() {
    local f="$1" want=":$2" line found=()
    while IFS= read -r line; do
        [[ ! "$line" =~ ^[[:space:]]*depends_on[[:space:]]+macos:[[:space:]]*(.*[^[:space:]]) ]] \
            || found+=("${BASH_REMATCH[1]}")
    done <"$f"
    REPLY="${found[*]:-none}"
    [ "$REPLY" != "$want" ] || { REPLY=""; return 0; }
    REPLY="needs exactly \`depends_on macos: $want\`, has $REPLY"
}

# check_cask <cask> <file> <repo> <path> <var>: what is wrong, empty when the floor is held.
check_cask() {
    local name="$1" f="$2" repo="$3" path="$4" var="$5" version="" line rc=0 ref floor
    while IFS= read -r line; do
        [[ ! "$line" =~ ^[[:space:]]*version[[:space:]]+\"([^\"]+)\" ]] || { version="${BASH_REMATCH[1]}"; break; }
    done <"$f"
    [ -n "$version" ] || { REPLY="Casks/$name.rb declares no version"; return; }
    ref="v$version"
    fetch_producer_file "$repo" "$ref" "$path" || rc=$?
    if [ "$rc" -eq 44 ]; then
        info "$name: $repo $ref predates $path; reading the default branch" >&2
        ref=HEAD rc=0
        fetch_producer_file "$repo" "$ref" "$path" || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        REPLY="could not read $repo:$path at $ref (exit $rc): the floor is unchecked, not held"
        return
    fi
    floor_from_cmake "$REPLY" "$var" || { REPLY="$repo:$path at $ref sets no $var"; return; }
    floor="$REPLY"
    codename_for "$floor" || { REPLY="Homebrew has no codename for macOS $floor ($repo at $ref)"; return; }
    cask_floor_problems "$f" "$REPLY"
    [ -z "$REPLY" ] || REPLY="Casks/$name.rb: $REPLY ($repo floor is $floor at $ref)"
}

main() {
    local bad=0 row name repo path var f
    for row in "${CASK_FLOORS[@]}"; do
        read -r name repo path var <<<"$row"
        f="$HERE/Casks/$name.rb"
        if [ ! -f "$f" ]; then
            err "Casks/$name.rb is listed in CASK_FLOORS but does not exist"; bad=1; continue
        fi
        check_cask "$name" "$f" "$repo" "$path" "$var"
        if [ -n "$REPLY" ]; then
            bad=1
            err "$REPLY"
        else
            ok "Casks/$name.rb: depends_on macos matches $repo's $path"
        fi
    done
    return "$bad"
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi
