#!/bin/bash
# Render the Nightglass mockup artboards to 2x PNG previews in screens/.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/screens"
mkdir -p "$OUT"
CHROME="${CHROME:-chromium}"
PY="${PY:-python3}"

render() {
  local id="$1" h="$2" name="$3"
  "$CHROME" --headless=new --no-sandbox --disable-gpu --hide-scrollbars \
    --force-device-scale-factor=2 --window-size=1020,"$h" \
    --virtual-time-budget=2500 \
    --screenshot="$OUT/$name.png" \
    "file://$HERE/mockup.html?only=$id" 2>/dev/null
  echo "rendered $name.png"
}

render s01 630 01-panel-plan
render s02 630 02-panel-journey
render s03 630 03-hero-no-dungeon
render s04 630 04-hero-no-plan
render s05 488 05-hud
render s06 474 06-map-only
render s07 930 07-design-kit

# before/after sheet (needs the crops from the renders above)
"$PY" "$HERE/crops.py"
"$CHROME" --headless=new --no-sandbox --disable-gpu --hide-scrollbars \
  --force-device-scale-factor=2 --window-size=1020,1090 \
  --virtual-time-budget=2500 \
  --screenshot="$OUT/08-before-after.png" \
  "file://$HERE/before-after.html" 2>/dev/null
echo "rendered 08-before-after.png"
