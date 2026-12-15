#!/usr/bin/env bash
# Per-repo gate entry point. Declares which toolchains this repo contains and
# delegates; it holds no gate logic of its own.
#   --staged : pre-commit scope (fast) — layer 1 only
#   --full   : pre-push scope — every layer
set -euo pipefail
GOH="${GOH_DIR:-${GOH:-$HOME/.local/share/goh/root}}"
# bash >= 5, never Apple's 3.2 (goh lib/bash5.sh): re-execs under one, or dies naming the fix.
# shellcheck source=/dev/null
. "$GOH/lib/bash5.sh" || exit; goh_bash5 "$@"

# Informational flags never reach the gates below.
case "${1:-}" in
  -h|--help)
    echo "usage: gate.sh [--staged | --full | --doctor [repo] | --help]"
    exit 0 ;;
  --doctor)  exec bash "$GOH/gates/doctor.sh" "${2:-$PWD}" ;;
esac

export GOH_DIR="$GOH"

case "${1:-}" in
  --full)
    # Every layer: the steps .gatesrc declares in GOH_CI_STEPS (GOH_CI_JOBS at once).
    # There is no CI behind this tap; this IS the gate a bump must pass.
    cd "${BASH_SOURCE[0]%/*}/.."
    exec "$GOH/gates/local_ci.sh" "$PWD"
    ;;
  *)
    exec "$GOH/gates/structural.sh" "$@"
    ;;
esac
