#!/bin/bash
# run-linux.sh -- the emulated-client UI layer ON LINUX: build a throwaway
# wowlua package from a Dungeon Preflight tree and run dev/wowlua/tests against
# it, with the host's glibc side-loaded if needed.
#
#   bash dev/wowlua/run-linux.sh [SRC_DIR] [FILTER...]     # default DungeonPreflight
#
# BLESS=1 is REFUSED here (exit 2): a golden is a picture of the PLAYER's
# client, and this machine has no client texture data -- it would bless the
# emulator's magenta placeholders as truth. Bless on the game PC with run.sh.
#
# It stages and runs exactly like run.sh (Windows): `test --flavor camelot
# --color never`, and `-u` under BLESS=1. What differs is only the binary and
# the paths -- ensure-wowlua.sh picks the GNU tarball under ~/.local/
# facteur-tooling (the pinned release is shared with the Facteur project) and,
# when the host glibc is older than the binary's floor (Debian 13 = 2.41,
# wowlua wants 2.43+), hands back a wrapper that side-loads a pinned libc6.
# Extra arguments are passed to wowlua as test filters (`path::name` selects
# one test).
#
# WOWLUA_WOW_PATH: the gateway renders with the player's own FONTS (20 TTFs
# staged at ~/.wowlua/wowpath), so that tree is handed to wowlua when it is
# there and no path was given. It changes nothing about pixel truth -- stage.sh
# answers clientTextures by whether the path carries the client's Data/ (CASC),
# and a fonts-only tree does not -- so pixel asserts stay SKIPPED with their
# reason. A real install (Data/ present) is used as given; there they RUN.
# `test.blizzard-ui = true` still lets wowlua pull Blizzard's camelot FrameXML
# from its own cache (~/.wowlua/cache/blizzard-ui), so no game client is
# needed for screenshots.
#
# Prints PASS / FAIL / SKIPPED counts and exits 1 unless: >= 1 test ran, 0
# failed, no compile error. (House rule: count lines, never trust an exit
# code -- a run that executed ZERO tests must not read as green; that is what
# `wowlua test` without --flavor does.)
set -u
if [ "${BLESS:-0}" = "1" ]; then
  echo "REFUSED: BLESS=1 does not run on the gateway -- goldens are the player's client's pixels."
  echo "  Bless on the game PC: BLESS=1 bash dev/wowlua/run.sh   (then LOOK at every PNG)"
  echo "  Here pixel asserts print as '- name (no client texture data ...)' and count in SKIPPED."
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
SRC="${1:-$REPO/DungeonPreflight}"; [ $# -gt 0 ] && shift
FILTERS=("$@")
if [ -z "${WOWLUA_WOW_PATH:-}" ] && [ -d "$HOME/.wowlua/wowpath/Fonts" ]; then
  export WOWLUA_WOW_PATH="$HOME/.wowlua/wowpath"
fi

WOWLUA="$(bash "$HERE/ensure-wowlua.sh")" || { echo "FAIL wowlua: could not install the pinned binary (see above)"; exit 2; }
STAGE="$(bash "$HERE/stage.sh" "$SRC" "${STAGE_DIR:-$REPO/.wowlua-stage}")" || { echo "FAIL wowlua: staging failed"; exit 2; }
cd "$STAGE" || exit 2

ARGS=(test --flavor camelot --color never)
ARGS+=("${FILTERS[@]}")

LOG="${WOWLUA_LOG:-$REPO/wowlua-run.log}"
# A golden wowlua CREATES because it was missing is a silent bless: wowlua
# writes the file and reports the test as PASS, so a renamed or retired
# assert reads green on a picture nobody has looked at. Snapshot the goldens
# before and after, and count every PNG this run invented as a FAILED assert
# unless BLESS=1 asked for it (goldens are the player's pixels, looked at, or
# they are not truth).
goldens() {
  find tests/__screenshots__ tests/__snapshots__ -type f -name '*.png' \
    ! -name '*.actual.png' ! -name '*.diff.png' 2>/dev/null | LC_ALL=C sort
}
goldens_before="$(goldens)"
"$WOWLUA" "${ARGS[@]}" > "$LOG" 2>&1
rc=$?

passed=$(grep -c -E '^[[:space:]]+✓' "$LOG")
failed=$(grep -c -E '^[[:space:]]+✗' "$LOG")
skipped=$(grep -c -E '^[[:space:]]+-[[:space:]]' "$LOG")
compile=$(grep -c -E 'it does not compile|^error\[E0' "$LOG")
new_goldens="$(LC_ALL=C comm -13 <(printf '%s\n' "$goldens_before") <(goldens) | sed '/^$/d')"
if [ -n "$new_goldens" ]; then
  n=$(printf '%s\n' "$new_goldens" | grep -c .)
  printf '%s\n' "$new_goldens" | sed 's/^/  NEW golden, written without BLESS=1: /'
  echo "  -> wowlua passes a MISSING golden by creating it; counted as $n FAILED assert(s). Bless on the game PC."
  failed=$((failed + n))
fi
grep -E '^[[:space:]]+(✓|✗)|^[[:space:]]+-[[:space:]]|^ (PASS|FAIL) |^[[:space:]]+(wowlua/|at tests/|expected |mock\.|attempt to)' "$LOG" | sed 's/^/  /' | cut -c1-260 | head -80
echo "== wowlua :: PASS=$passed FAIL=$failed SKIPPED=$skipped compile_errors=$compile exit=$rc =="
echo "== full run log: $LOG =="

if [ "${passed}" = 0 ]; then
  echo "== ZERO TESTS RAN -- counted as FAIL, never as green (missing --flavor is the usual cause) =="
fi
find "$STAGE/tests" -name '*.diff.png' 2>/dev/null | sed 's/^/  diff: /' | head -25

if [ "$failed" != 0 ] || [ "$compile" != 0 ] || [ "$passed" = 0 ]; then exit 1; fi
exit 0
