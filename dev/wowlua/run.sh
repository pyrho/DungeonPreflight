#!/bin/bash
# run.sh -- the emulated-client UI layer: build a throwaway wowlua package from
# a Dungeon Preflight tree and run dev/wowlua/tests against it.
#
#   bash dev/wowlua/run.sh [SRC_DIR]          # default DungeonPreflight
#   BLESS=1 bash dev/wowlua/run.sh [SRC_DIR]  # rewrite the screenshot goldens
#
# On Linux this dispatches to run-linux.sh (glibc side-load, BLESS refused).
# On Windows (Git Bash / MSYS) it runs the native binary against the game
# install. Prints PASS / FAIL counts and exits 1 unless: >= 1 test ran, 0
# failed, and the run did not stop on a compile error. Nothing under the
# install is written.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
case "$(uname -s 2>/dev/null || echo unknown)" in
  Linux) exec bash "$HERE/run-linux.sh" "$@" ;;
esac

REPO="$(cd "$HERE/../.." && pwd)"
SRC="${1:-$REPO/DungeonPreflight}"
export WOWLUA_WOW_PATH="${WOWLUA_WOW_PATH:-C:/Program Files (x86)/Battle.net/World of Warcraft}"
# BLESS needs the client's real PIXELS. "The directory exists" is not enough
# -- the gateway has the player's FONTS staged at ~/.wowlua/wowpath, which is
# not a client; a bless there would write goldens with the magenta icon
# placeholder and DROP the ones it never compared. textures.sh answers it
# (the client's Data/ CASC), the same rule stage.sh writes into
# tests/machine.wowlua.
read -r hasTextures why_no_textures < <(bash "$HERE/textures.sh" "$WOWLUA_WOW_PATH")
if [ "${BLESS:-0}" = "1" ] && [ "$hasTextures" != "true" ]; then
  echo "REFUSED: BLESS=1 wants the game install's textures at '$WOWLUA_WOW_PATH' ($why_no_textures)"
  echo "  -u would write goldens with the placeholder and DROP every golden it never compared."
  exit 2
fi
WOWLUA="$(bash "$HERE/ensure-wowlua.sh")" || { echo "FAIL wowlua: could not install the pinned binary"; exit 2; }

STAGE="$(bash "$HERE/stage.sh" "$SRC" "${STAGE_DIR:-$REPO/.wowlua-stage}")" || { echo "FAIL wowlua: staging failed"; exit 2; }
cd "$STAGE" || exit 2

ARGS=(test --flavor camelot --color never)
[ "${BLESS:-0}" = "1" ] && ARGS+=(-u)
OUT="$(mktemp "${TMPDIR:-/tmp}/wowlua-run.XXXXXX")"
# A golden wowlua CREATES because it was missing is a silent bless: count
# every PNG this run invented as a FAILED assert unless BLESS=1 asked for it.
goldens() {
  find tests/__screenshots__ tests/__snapshots__ -type f -name '*.png' \
    ! -name '*.actual.png' ! -name '*.diff.png' 2>/dev/null | LC_ALL=C sort
}
goldens_before="$(goldens)"
"$WOWLUA" "${ARGS[@]}" > "$OUT" 2>&1
rc=$?

passed=$(grep -c -E '^[[:space:]]+✓' "$OUT")
failed=$(grep -c -E '^[[:space:]]+✗' "$OUT")
skipped=$(grep -c -E '^[[:space:]]+-[[:space:]]' "$OUT")
compile=$(grep -c -E 'it does not compile|^error\[E0' "$OUT")
new_goldens="$(LC_ALL=C comm -13 <(printf '%s\n' "$goldens_before") <(goldens) | sed '/^$/d')"
if [ -n "$new_goldens" ]; then
  n=$(printf '%s\n' "$new_goldens" | grep -c .)
  if [ "${BLESS:-0}" = "1" ]; then
    printf '%s\n' "$new_goldens" | sed 's/^/  blessed (new): /'
  else
    printf '%s\n' "$new_goldens" | sed 's/^/  NEW golden, written without BLESS=1: /'
    echo "  -> wowlua passes a MISSING golden by creating it; counted as $n FAILED assert(s). Re-run with BLESS=1 and LOOK at the PNGs."
    failed=$((failed + n))
  fi
fi
grep -E '^[[:space:]]+(✓|✗)|^[[:space:]]+-[[:space:]]|^ (PASS|FAIL) |^[[:space:]]+(wowlua/|at tests/|expected |mock\.|attempt to)' "$OUT" | sed 's/^/  /' | cut -c1-260 | head -80
echo "== wowlua :: PASS=$passed FAIL=$failed SKIPPED=$skipped compile_errors=$compile exit=$rc =="

if [ "${BLESS:-0}" = "1" ] && [ "$failed" = 0 ]; then
  for d in __screenshots__ __snapshots__; do
    [ -d "$STAGE/tests/$d" ] && { rm -rf "$HERE/tests/$d"; cp -r "$STAGE/tests/$d" "$HERE/tests/$d"; }
  done
  echo "blessed: goldens copied to dev/wowlua/tests/ (LOOK at them before you commit)"
fi
find "$STAGE/tests" -name '*.diff.png' 2>/dev/null | sed 's/^/  diff: /' | head -5

rm -f "$OUT"
if [ "$failed" != 0 ] || [ "$compile" != 0 ] || [ "$passed" = 0 ]; then exit 1; fi
exit 0
