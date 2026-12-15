#!/usr/bin/env bash
# Tests for what `brew uninstall --cask divoom-control` runs (Casks/divoom-control.rb).
#
# The uninstall stops the app's helpers by ADDRESS, never by name: the identity each
# helper registered (its pid AND the moment it started), the executable's path inside
# the bundle being removed, and the holder of the tray's lock. The OS reuses pids, so
# the property to prove is not only that a helper dies but that a process the address
# does not name LIVES.
#
# Homebrew itself says what it would run: one `brew ruby` loads THIS CHECKOUT's cask and
# prints the executable and arguments, and every run below is those, so the test cannot
# drift from the shipped script.
#
# THE SANDBOX. The script sweeps an app directory and a home. Every run is handed a
# scratch directory for the first (refused below if Homebrew would pass another) and a
# scratch HOME or passwd entry for the second, so a machine running the real app keeps it.
set -euo pipefail
GOH="${GOH_DIR:-${GOH:-$HOME/.local/share/goh/root}}"
# bash >= 5, never Apple's 3.2 (goh lib/bash5.sh): re-execs under one, or dies naming the fix.
# shellcheck source=/dev/null
. "$GOH/lib/bash5.sh" || exit; goh_bash5 "$@"
# shellcheck source=/dev/null
. "$GOH/tui/lib.sh"

cd "${BASH_SOURCE[0]%/*}/../.."
CASK="$PWD/Casks/divoom-control.rb"
tmp="$(mktemp -d)"
declare -A pid=() in=() out=()
cleanup() {
    local p
    for p in "${pid[@]}"; do
        kill -9 "$p" 2>/dev/null || true   # one helper ignores TERM
        wait "$p" 2>/dev/null || true
    done
    rm -rf "$tmp"
}
trap cleanup EXIT

fails=0
expect() {  # expect <name> <needle> <output>
    if [[ "$3" == *"$2"* ]]; then ok "$1"; else
        err "$1: wanted $(printf '%q' "$2"), got: ${3:-(nothing)}"; fails=$((fails + 1))
    fi
}

# ── what Homebrew would run ─────────────────────────────────────────────────
# The content loader is named outright: brew refuses a bare path outside a tap, the
# token would load the INSTALLED tap's copy, and Homebrew 7 reads a string given to
# CaskLoader.load as a cask name.
cat >"$tmp/load_uninstall.rb" <<'RUBY'
cask_file, *runs = ARGV
runs.each_slice(2) do |out, appdir|
  cask = Cask::CaskLoader::FromContentLoader.new(File.read(cask_file)).load(config: nil)
  cask.config = Cask::Config.new(explicit: { appdir: appdir }) unless appdir.empty?
  script = cask.artifacts.grep(Cask::Artifact::Uninstall).first.directives.fetch(:script)
  File.write(out, [script.fetch(:executable), *script.fetch(:args)].join("\0") + "\0")
end
RUBY
apps="$tmp/Odd Apps Dir"
HOMEBREW_NO_AUTO_UPDATE=1 brew ruby "$tmp/load_uninstall.rb" "$CASK" "$tmp/odd" "$apps" "$tmp/default" ""
mapfile -d '' -t stop <"$tmp/odd"
mapfile -d '' -t default <"$tmp/default"
expect "with no --appdir the script sweeps Homebrew's default" "[/Applications]" "[${default[-1]}]"
[ "${stop[-1]}" = "$apps" ] \
    || die "uninstall identity: --appdir=$apps reaches the script as '${stop[-1]}'; nothing was run (it would sweep the real app)"
ok "the directory given to --appdir reaches the script"
# The embedded script gets the lint goh gives a tracked shell file.
lint="$(shellcheck --severity=error -s sh - <<<"${stop[2]}" || echo "exit $?")"
expect "the script passes shellcheck at severity=error" "[]" "[$lint]"

# ── helpers ─────────────────────────────────────────────────────────────────
# A helper is /bin/cat under the path the case needs (`ps` shows the path it was started
# by), between two fifos. It echoes a line while it lives; once it is gone, or a signal
# for it is pending, the read ends at end of file. So nothing here sleeps or polls.
mkdir -p "$tmp/bin" "$tmp/fifo"
start() {  # start <name> <exe> [<lock it holds>] [ignore-term]
    local w r
    mkdir -p "${2%/*}"
    [ -e "$2" ] || ln -s /bin/cat "$2"
    mkfifo "$tmp/fifo/$1.in" "$tmp/fifo/$1.out"
    exec {w}<>"$tmp/fifo/$1.in"   # both ends, so a write to a dead helper is no SIGPIPE
    ( [ -z "${4:-}" ] || trap '' TERM
      exec "$2" <"$tmp/fifo/$1.in" >"$tmp/fifo/$1.out" 9<"${3:-/dev/null}" ) &
    pid[$1]=$!
    [ -z "${4:-}" ] || disown "$!"   # or bash prints its own "Killed: 9" notice
    exec {r}<"$tmp/fifo/$1.out"
    in[$1]=$w out[$1]=$r
    answers "$1" || die "uninstall identity: the stand-in helper $1 did not start"
}
answers() {  # answers <name>: 0 while it echoes, 1 at end of file, >128 at the deadline
    printf '%s\n' "$1" >&"${in[$1]}"
    read -r -t 30 _ <&"${out[$1]}"
}
fate() {  # fate <name> <alive|TERM> <what that shows>: TERM is what ended it, KILL would be "exit 137"
    local rc=0 got
    answers "$1" || rc=$?
    case "$rc" in
        0) got=alive ;;
        1) rc=0; wait "${pid[$1]}" 2>/dev/null || rc=$?
           [ "$rc" = 143 ] && got=TERM || got="exit $rc" ;;
        *) got="no answer" ;;
    esac
    expect "$3" "[$2]" "[$got]"
}
identity() {  # identity <file> <name> [<started>]: what the app writes for a helper it spawned
    local started="${3:-}"
    [ -n "$started" ] || read -r started < <(env LC_ALL=C /bin/ps -p "${pid[$2]}" -o lstart=)
    mkdir -p "${1%/*}"
    printf '{\n  "pid": %s,\n  "started": "%s",\n  "command": "divoomd",\n  "written_at": 0\n}\n' \
        "${pid[$2]}" "$started" >"$1"
}

# The passwd entry: the script resolves `id` through PATH so that a test can stand in.
cat >"$tmp/bin/id" <<SHIM
#!/bin/sh
case "\$1" in
  -un) echo "divoom-test-user" ;;
  -P)  echo "divoom-test-user:********:501:20::0:0:Divoom Test:$tmp/passwd:/bin/sh" ;;
esac
SHIM
chmod +x "$tmp/bin/id"
uninstall() {  # uninstall [VAR=value...]: run it with only these of HOME and DIVOOM_IDENTITY_DIR
    env -u HOME -u DIVOOM_IDENTITY_DIR PATH="$tmp/bin:$PATH" "$@" "${stop[@]}" >"$tmp/said"
}
rundir=.config/divoom-control/run

start home "$tmp/opt/home";     identity "$tmp/home/$rundir/divoomd.pid" home
start passwd "$tmp/opt/passwd"; identity "$tmp/passwd/$rundir/divoomd.pid" passwd

# ── by identity ─────────────────────────────────────────────────────────────
start named "$tmp/opt/named";       identity "$tmp/run/divoomd.pid" named
start recycled "$tmp/opt/recycled"; identity "$tmp/run/divoom-menubar.pid" recycled "Mon Jan  1 00:00:00 1990"
echo '{"started": "Mon Jan  1 00:00:00 1990"}' >"$tmp/run/no-pid.pid"
echo '{"pid": 999999, "started": "Mon Jan  1 00:00:00 1990"}' >"$tmp/run/gone.pid"
uninstall DIVOOM_IDENTITY_DIR="$tmp/run" HOME="$tmp/home"
fate named TERM "the process an identity names is stopped"
fate recycled alive "a process that only reuses the pid is left alive"
expect "one helper is counted as stopped" "stopped 1 helper" "$(<"$tmp/said")"
expect "every identity acted on is cleared" "$tmp/run/*.pid" "$(printf '%s ' "$tmp/run/"*.pid)"
fate home alive "a named identity directory wins over HOME"

# ── whose home ──────────────────────────────────────────────────────────────
uninstall HOME="$tmp/empty"
expect "a home with no identities stops nothing" "no helper was stopped" "$(<"$tmp/said")"
expect "and says where it looked" "$tmp/empty/$rundir" "$(<"$tmp/said")"
fate home alive "another home's helper is left alive"
uninstall HOME="$tmp/home"
fate home TERM "the identities are found under HOME"
fate passwd alive "HOME wins over the passwd entry"
uninstall
fate passwd TERM "with HOME unset they are found in the passwd entry's home"

# ── by address: helpers that wrote no identity ──────────────────────────────
# The menu-bar agent and the MCP server write none. The look-alike's path CONTAINS the
# bundle's without starting with it, as another volume's copy of the app does.
bundle="$apps/Divoom.app/Contents"
lock="$tmp/sweep/$rundir/divoom-menubar.lock"
mkdir -p "${lock%/*}"
: >"$lock"
start agent "$bundle/Helpers/Divoom Menubar.app/Contents/MacOS/divoom-menubar"
start mcp "$bundle/Helpers/divoomd.app/Contents/MacOS/divoomd"
start tray "$tmp/opt/divoom-menubar" "$lock"
start lookalike "$tmp/copy$bundle/MacOS/divoom-menubar"
uninstall HOME="$tmp/sweep"
fate agent TERM "the menu-bar helper in the bundle is stopped"
fate mcp TERM "every other process running out of the bundle is stopped"
fate tray TERM "the holder of the tray's lock is stopped, wherever its app is"
fate lookalike alive "a process of another copy of the app is left alive"
expect "three helpers are counted as stopped" "stopped 3 helper" "$(<"$tmp/said")"

# A helper that ignores TERM has ten waits of 0.3 s to go, then is killed. Each wait is
# printed instead of slept: this is the one run that is not the script to the letter.
start stubborn "$bundle/MacOS/stubborn" "" ignore-term
stop[2]="${stop[2]/'/bin/sleep 0.3'/echo WAIT 0.3}"
uninstall HOME="$tmp/sweep"
rc=0; answers stubborn || rc=$?
expect "a helper that ignores TERM is killed" "[1]" "[$rc]"
expect "after ten waits of 0.3 s" "[10]" "[$(grep -cx 'WAIT 0.3' "$tmp/said")]"

[ "$fails" -eq 0 ] || { err "uninstall identity: $(counted "$fails" test) failed"; exit 1; }
ok "uninstall identity: every helper the app can leave behind is stopped, and nothing else is"
