#!/usr/bin/env bash
# Tap consistency: the three defects that have shipped or nearly shipped from here.
#
# WHY THIS EXISTS. `a0a1f59` shipped multitop 0.49.0 with its two agent `resource`
# URLs still naming v0.47.3 — the formula looked bumped, the artifacts were three
# releases stale, and nothing noticed until a user got a mismatched agent. Every
# other property of the file was correct. goh's `tap_bump.sh` produces BOTH of the
# first two defects on today's files (a one-url bump helper rewrites `url` and
# forgets `resource`), so this is the gate that script runs against.
#
# Three checks, per file, each failing for its OWN reason:
#   1. every `resource` URL names the SAME tag as the file's main `url`/`version`
#   2. no two `sha256` lines in one file are equal (a resource sha copied from the
#      tarball's, which is what a careless hand-bump does)
#   3. the file ends with a newline
#
# Each check leaves its findings, one line each, in the array PROBLEMS, and names WHICH
# defect it found: a gate that reports "tap broken" sends an operator to diff five
# files instead of reading one line. `tools/tests/test_tap_consistency.sh` holds each
# one to its words on a fixture.
#
# `brew style` is a SEPARATE gate step: it needs Homebrew's Ruby, and
# folding it in here would make this gate silently weaker on a machine without
# `brew` rather than honestly absent.
set -euo pipefail
GOH="${GOH_DIR:-${GOH:-$HOME/.local/share/goh/root}}"
# bash >= 5, never Apple's 3.2 (goh lib/bash5.sh): re-execs under one, or dies naming the fix.
# shellcheck source=/dev/null
. "$GOH/lib/bash5.sh" || exit; goh_bash5 "$@"

HERE="${BASH_SOURCE[0]%/*}/.."
# shellcheck source=tools/tap_files.sh
. "$HERE/tools/tap_files.sh"

# Set PROBLEMS to what is wrong with the package file $1; empty when it is consistent.
tap_file_problems() {
    local f="$1" lines=() line declared="" tag="" sha
    local -A shas=()
    PROBLEMS=()
    mapfile lines <"$f"   # each line keeps its newline

    # The version the file DECLARES, in either of the two shapes this tap uses:
    #   Formula: a literal tag in the main url, .../archive/refs/tags/v0.55.0.tar.gz
    #   Cask:    `version "0.15.1"` with urls built from `v#{version}`
    # Both come back bare (no `v`) so one comparison covers both.
    for line in "${lines[@]}"; do
        if [ -z "$declared" ] && [[ "$line" =~ ^[[:space:]]*version[[:space:]]+\"([0-9]+(\.[0-9]+)+)\" ]]; then
            declared="${BASH_REMATCH[1]}"
        elif [ -z "$tag" ] && [[ "$line" =~ /tags/v([0-9]+(\.[0-9]+)+)\.tar\.gz ]]; then
            tag="${BASH_REMATCH[1]}"
        fi
    done
    declared="${declared:-$tag}"

    # 1. every url must pin the version the file DECLARES. A url may name the
    #    literal tag or interpolate `#{version}` -- a Cask built that way cannot
    #    drift, which is why it is accepted rather than flagged. What is NOT
    #    acceptable is a url with no tag at all (`/latest/`, a bare branch): a
    #    moving target in a versioned tap, and the shape a hand-bump produces.
    # 2. no two shas equal -- a resource sha copied from the tarball's.
    [ -n "$declared" ] \
        || PROBLEMS+=("no version declared (expected \`version \"X.Y[.Z]\"\` or a .../tags/vX.Y[.Z].tar.gz url)")
    for line in "${lines[@]}"; do
        if [[ "$line" =~ ^[[:space:]]+sha256\ \"([^\"]*)\" ]]; then
            sha="${BASH_REMATCH[1]}"
            shas[_$sha]+=x
            [ "${shas[_$sha]}" != xx ] \
                || PROBLEMS+=("sha256 \"$sha\" appears more than once (a resource sha copied from another)")
        elif [ -n "$declared" ] && [[ "$line" =~ ^[[:space:]]+(url\ \"[^$'\n']*) ]]; then
            line="${BASH_REMATCH[1]}"
            [[ "$line" != *'#{version}'* ]] || continue   # interpolated: pinned by construction
            if [[ ! "$line" =~ .*/v([0-9]+(\.[0-9]+)+)[./\"] ]]; then
                PROBLEMS+=("url names no version tag (a moving target in a versioned tap): $line")
            elif [ "${BASH_REMATCH[1]}" != "$declared" ]; then
                PROBLEMS+=("url names v${BASH_REMATCH[1]} but the file declares $declared (a0a1f59): $line")
            fi
        fi
    done

    # 3. a trailing newline.
    [[ "${#lines[@]}" -eq 0 || "${lines[-1]}" == *$'\n' ]] \
        || PROBLEMS+=("file does not end with a newline")
}

# README parity: every package in Formula/ and Casks/ has a README row, and
# every README row names a package that exists.
#
# Read from the INSTALL COMMAND rather than the display name, because the display
# names are prose ("Divoom Control", "ZTools") while the command carries the token
# brew actually resolves. Matching on the pretty name would need a hand-maintained
# synonym table, which is the same drift in a different file.
readme_problems() {
    local line f name readme="$HERE/README.md"
    local -A documented=() shipped=()
    PROBLEMS=()
    [ -f "$readme" ] || { PROBLEMS=("README.md is missing"); return; }

    while IFS= read -r line || [ -n "$line" ]; do
        [[ ! "$line" =~ brew\ install\ (--cask\ )?ztomer/tap/([A-Za-z0-9._-]+) ]] || documented[${BASH_REMATCH[2]}]=1
    done <"$readme"
    package_files
    for f in "${PACKAGES[@]}"; do
        name="${f##*/}"
        shipped[${name%.rb}]=1
    done

    for name in "${!shipped[@]}"; do
        [ -n "${documented[$name]:-}" ] \
            || PROBLEMS+=("$name has a Formula/Cask but no README row (add one, or the file should not ship)")
    done
    for name in "${!documented[@]}"; do
        [ -n "${shipped[$name]:-}" ] \
            || PROBLEMS+=("README documents $name but there is no Formula/$name.rb or Casks/$name.rb")
    done
}


# Untracked package files (D.TAPDIRT): a Formula/Cask on disk that git does not
# track never ships -- nothing pushes it -- yet every other check here judges it
# as if it did. Releases bump through a temporary clone (goh release.sh) and
# commit via tap_bump.sh, so an untracked package is a hand-write: name it as
# that, rather than letting it surface as a README-parity failure that sends
# the operator to add a row for a package that does not exist.
# Outside the tap's own git checkout (a test fixture) there is nothing to compare.
untracked_problems() {
    local f
    PROBLEMS=()
    in_own_checkout || return 0
    while IFS= read -r f; do
        PROBLEMS+=("$f is untracked: no release writes here (bump through tap_bump.sh, or delete it)")
    done < <(git -C "$HERE" ls-files --others --exclude-standard -- Formula Casks)
}

# report <what was judged> <what to say when it is clean>: print PROBLEMS, 1 when there are any.
report() {
    if [ "${#PROBLEMS[@]}" -eq 0 ]; then
        [ -z "$2" ] || printf 'ok: %s\n' "$2"
        return 0
    fi
    printf 'FAIL: %s\n' "$1" >&2
    printf '  %s\n' "${PROBLEMS[@]}" >&2
    return 1
}

main() {
    local bad=0 f packages
    package_files
    packages=("${PACKAGES[@]}")
    for f in "${packages[@]}"; do
        tap_file_problems "$f"
        report "${f#"$HERE"/}" "${f#"$HERE"/}" || bad=1
    done
    untracked_problems
    report "package files git does not track" "" || bad=1
    readme_problems
    report "README.md vs the packages on disk" \
        "README.md documents every package on disk, and every row ships" || bad=1
    return "$bad"
}

# Sourced by the test; run for real otherwise.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi
