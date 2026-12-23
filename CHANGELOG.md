# Changelog

What changed in the tap itself. A version bump is its own commit
(`<name> v<version>`), and what a release does is in its producer's changelog,
so neither is repeated here. The ROADMAP holds only what is OPEN.

This file starts at 2026-10-14, where the tap began gating its own bumps; the
history before it is the git log.

## ztools downloads from ztomer/puny-eval _(2026-12-23)_

- The ztools repository moved to `ztomer/puny-eval` and the old one is gone. The formula keeps its name, and
  the version is still 4.2.0; only the address and the archive's checksum changed.

## The tap's scripts run on bash 5, and its three tests run the gate itself _(2026-12-15)_

- Every bash file here starts with goh's bash 5 guard (`lib/bash5.sh`): started
  by Apple's 3.2 it runs itself again under a bash 5, or stops naming the fix.
  `contains_line`, the membership helper that 3.2 needed, is an associative
  array now.
- The three tests drive the gate step's own `main`, or the cask's own uninstall
  script, over a fixture and read what it prints and returns, so a finding that
  no longer fails the gate is red. Before, they called the helper functions.
- `tools/tests/test_cask_uninstall_identity.sh` also covers a process of
  another copy of the app, a second process in the bundle, a helper that
  ignores TERM, and the appdir Homebrew resolves when none is given.
- The scripts answer in variables instead of subshells, with the same verdict
  as before on every version of every package file in this repo's history.
- `roadmap_seed.json` is gone with the four dead roadmap ids it excused.

## No hosted CI _(2026-11-30)_

A public repo's Actions cannot resolve the private gate harness, so the
workflow went (`aa4bd1d`). The pre-push hook and `tap_bump.sh` run the whole
gate, three steps at once (`f841a7a`).

## Every package bumps through one path _(2026-10-17 to 2026-11-08)_

All five producers push through goh's `tools/release-kit/tap_bump.sh`, which
runs this tap's gate in a fresh clone and pushes nothing on red. Each one was
proved by its next real release, antiknob last (`cc92f15`).

## The divoom-control cask stops its helpers by what they are, not by name _(2026-10-20 to 2026-11-02)_

`brew uninstall` used to end the app's helpers with a name pattern, which also
reaches processes the app does not own. The uninstall script now stops:

- the process each identity file (`run/*.pid`) names, and only while its start
  time still matches, so a reused pid is left alone;
- every process running out of the installed bundle, wherever `--appdir` put
  it: the cask passes its own `appdir` (D.UNINSTDIR);
- the holder of the menu-bar agent's single-instance lock.

The kill-by-name gate has no exemption left, and
`tools/tests/test_cask_uninstall_identity.sh` runs the cask's own script.

## The consistency gate has a test _(2026-10-19)_

`tools/tests/test_tap_consistency.sh`: the two shapes this tap ships stay
green, and each defect goes red naming itself.

## The tap's gate runs the steps it declares _(2026-10-18)_

`tools/gate.sh --full` ran the structural layer alone; it runs every step of
`GOH_CI_STEPS` now (`731d9a1`). `tools/cask_floor.sh` holds CadGoose's
`depends_on macos:` to the floor its producer writes. `tools/brew_style.sh`
styles a copy under `$TMPDIR`, because `brew style` drops Homebrew's config
under a hidden path component (`b03dc29`).

## brew style in the gate _(2026-10-15)_

Without `brew` the step says it was skipped and exits 1, so a tap that cannot
check itself never looks clean; `TAP_STYLE_OPTIONAL=1` makes that a warning.

## The tap consistency gate _(2026-10-15)_

`tools/tap_consistency.sh`: every url pins the version its file declares, no
`sha256` appears twice in a file, and the file ends with a newline. The case
behind it is `a0a1f59`: multitop 0.49.0 shipped with both agent urls still at
v0.47.3. The README is checked too: every package has a row and every row a
package, matched on the install command, since display names are prose.

## Every scanner declares its floor _(2026-10-14)_

`.gatesrc` gives each goh scanner a floor. A full scan that reads less has lost
its subject and is red, not clean. Lower a floor with the tree, in the same
commit.
