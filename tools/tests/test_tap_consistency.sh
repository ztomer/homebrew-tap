#!/usr/bin/env bash
# Tests for tools/tap_consistency.sh -- the gate that catches the a0a1f59 class:
# a formula that LOOKS bumped while its resource urls still name an old tag.
#
# The gate reads everything under $HERE, so each case is a fixture tap: two clean
# packages with their README rows, plus one defect. Each defect must be NAMED (an
# operator reads one line, not five files) and must fail the run.
set -euo pipefail
GOH="${GOH_DIR:-${GOH:-$HOME/.local/share/goh/root}}"
# bash >= 5, never Apple's 3.2 (goh lib/bash5.sh): re-execs under one, or dies naming the fix.
# shellcheck source=/dev/null
. "$GOH/lib/bash5.sh" || exit; goh_bash5 "$@"
# shellcheck source=/dev/null
. "$GOH/tui/lib.sh"
# shellcheck source=../tap_consistency.sh
. "${BASH_SOURCE[0]%/*}/../tap_consistency.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0

expect() {  # expect <name> <needle> <output>
    if [[ "$3" == *"$2"* ]]; then ok "$1"; else
        err "$1: wanted $(printf '%q' "$2"), got: ${3:-(nothing)}"; fails=$((fails + 1))
    fi
}
run() {  # run: OUT is what the gate step prints for the tap at $HERE, then its exit status
    local rc=0
    main >"$tmp/out" 2>&1 || rc=$?
    OUT="[$(<"$tmp/out")"$'\n'"exit $rc]"
}

HERE="$tmp/tap"
mkdir -p "$HERE/Formula" "$HERE/Casks"
cat >"$HERE/Formula/pinned.rb" <<'EOF'
class Pinned < Formula
  url "https://github.com/o/r/archive/refs/tags/v0.55.0.tar.gz"
  sha256 "1111111111111111111111111111111111111111111111111111111111111111"
  resource "agent" do
    url "https://github.com/o/r/releases/download/v0.55.0/agent"
    sha256 "2222222222222222222222222222222222222222222222222222222222222222"
  end
end
EOF
cat >"$HERE/Casks/interpolated.rb" <<'EOF'
cask "interpolated" do
  version "1.2.3"
  url "https://example.com/Thing-v#{version}.dmg"
  sha256 "3333333333333333333333333333333333333333333333333333333333333333"
end
EOF
readme=$'brew install ztomer/tap/pinned\nbrew install --cask ztomer/tap/interpolated'
printf '%s\n' "$readme" >"$HERE/README.md"

# ── outside git: every package on disk is the tap's ─────────────────────────
judged=$'ok: Casks/interpolated.rb\nok: Formula/pinned.rb'
parity="ok: README.md documents every package on disk, and every row ships"
run
expect "the two shapes this tap ships, each with its README row" \
    "[$judged"$'\n'"$parity"$'\nexit 0]' "$OUT"

# ── README parity, both directions ──────────────────────────────────────────
printf '%s\n' "${readme%%$'\n'*}" >"$HERE/README.md"
run
expect "a package with no README row" "interpolated has a Formula/Cask but no README row" "$OUT"
expect "a package with no README row fails the run" "exit 1]" "$OUT"
printf '%s\nbrew install ztomer/tap/ghost\n' "$readme" >"$HERE/README.md"
run
expect "a README row with no package" \
    "README documents ghost but there is no Formula/ghost.rb or Casks/ghost.rb" "$OUT"
printf '%s\n' "$readme" >"$HERE/README.md"

# ── one defect per file ─────────────────────────────────────────────────────
formula="$(<"$HERE/Formula/pinned.rb")"
defect() {  # defect <name> <what the gate must say> <the file's text>: that and nothing else
    printf '%s' "$3" >"$tmp/defect.rb"
    tap_file_problems "$tmp/defect.rb"
    expect "$1" "[1 $2" "[${#PROBLEMS[@]} ${PROBLEMS[*]}]"
}
defect "a resource url left at an old tag (a0a1f59)" \
    "url names v0.47.3 but the file declares 0.55.0 (a0a1f59)" \
    "${formula/download\/v0.55.0/download\/v0.47.3}"$'\n'
defect "a url that names no version" "url names no version tag (a moving target in a versioned tap)" \
    "${formula/download\/v0.55.0/latest}"$'\n'
defect "a file that declares no version" "no version declared" "${formula/tags\/v0.55.0/main}"$'\n'
defect "a resource sha copied from the tarball's" \
    'sha256 "1111111111111111111111111111111111111111111111111111111111111111" appears more than once' \
    "${formula//2222/1111}"$'\n'
defect "a file that does not end with a newline" "file does not end with a newline" "$formula"
printf '%s' "$formula" >"$HERE/Formula/pinned.rb"
run
expect "a defect in a package fails the run" "exit 1]" "$OUT"
printf '%s\n' "$formula" >"$HERE/Formula/pinned.rb"

# ── a package file git does not track never ships (D.TAPDIRT) ───────────────
# A Formula/routines.rb sat untracked in the brew tap checkout for ten weeks and the
# gate judged it as if it shipped. It is named as untracked and as NOTHING ELSE: a
# README-parity failure would send the operator to add a row for a package that does
# not exist. `.git` is a FILE here, as in a worktree.
git init -q --separate-git-dir "$tmp/git" "$HERE"
git -C "$HERE" add Formula Casks
printf 'class Stray < Formula\nend\n' >"$HERE/Formula/stray.rb"
run
expect "a stray is named as untracked, and judged as nothing else" "[$judged
FAIL: package files git does not track
  Formula/stray.rb is untracked: no release writes here (bump through tap_bump.sh, or delete it)
$parity
exit 1]" "$OUT"

# A directory NESTED in another repo is not a checkout of its own: git answers for the
# parent there, and would call every file in it untracked.
HERE="$HERE/nested"
mkdir -p "$HERE/Formula"
printf 'class Stray < Formula\nend\n' >"$HERE/Formula/inner.rb"
untracked_problems
expect "a directory nested in another repo has nothing to compare" "[0]" "[${#PROBLEMS[@]}]"
package_files
expect "a directory nested in another repo lists its files" "[$HERE/Formula/inner.rb]" "[${PACKAGES[*]}]"

[ "$fails" -eq 0 ] || { err "tap_consistency: $(counted "$fails" test) failed"; exit 1; }
ok "tap_consistency: every planted defect went red, the clean fixture stayed green"
