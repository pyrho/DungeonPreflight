#!/bin/bash
# Gate and build the installable zip. Nothing is deployed from here.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
ver=$(grep -m1 '^## Version:' DungeonPreflight/DungeonPreflight.toc | sed 's/.*: *//')
echo "== checks"
lua5.1 dev/tests/run.lua | tail -1
lua5.1 dev/tests/ui.lua | tail -1
lua5.1 dev/tests/travel_contract.lua | tail -1
lua5.1 dev/tests/live_route.lua | tail -1
lua5.1 dev/tests/sunken_source.lua | tail -1
lua5.1 dev/tests/journal_data.lua | tail -1
lua5.1 dev/tests/journal_data_perf.lua | tail -1
lua5.1 dev/tests/questie_supplement.lua | tail -1
lua5.1 dev/tests/chain_planner.lua | tail -1
lua5.1 dev/tests/character_state.lua | tail -1
lua5.1 dev/tests/journal_flow.lua | tail -1
lua5.1 dev/tests/quest_event_freshness.lua | tail -1
lua5.1 dev/tests/preview_store.lua | tail -1
lua5.1 dev/tests/auto_replan.lua | tail -1
lua5.1 dev/tests/auto_flow.lua | tail -1
lua5.1 dev/tests/round.lua | tail -1
lua5.1 dev/tests/sunken_ui.lua | tail -1
lua5.1 dev/tests/hud.lua | tail -1
lua5.1 dev/tests/hearth_hint.lua | tail -1
lua5.1 dev/tests/pathlab_nav.lua | tail -1
lua5.1 dev/tests/travel_data.lua | tail -1
lua5.1 dev/tests/travel_engine.lua | tail -1
lua5.1 dev/tests/travel_context.lua | tail -1
python3 dev/tests/shell_texture.py
for f in DungeonPreflight/*.lua DungeonPreflight/Travel/*.lua dev/tests/*.lua; do luac5.1 -p "$f"; done
bash /home/pyrho/projects/facteur/tools/harness/foreverrules.sh DungeonPreflight | tail -1
# Emulated-client UI layer (dev/wowlua): real Blizzard UI, /dp click path,
# mock plan data. Screenshot goldens SKIP on texture-less machines.
bash dev/wowlua/run.sh | tail -3
echo "== zip $ver"
rm -f "DungeonPreflight-$ver.zip"
python3 - "$ver" <<'EOF'
import os, sys, zipfile
ver = sys.argv[1]
with zipfile.ZipFile("DungeonPreflight-%s.zip" % ver, "w", zipfile.ZIP_DEFLATED) as z:
    with open("DungeonPreflight/DungeonPreflight.toc", encoding="utf-8") as toc:
        files = [line.strip() for line in toc if line.strip() and not line.startswith("#")]
    files = ["DungeonPreflight.toc"] + files
    for f in files:
        p = os.path.join("DungeonPreflight", f.replace("\\", "/"))
        info = zipfile.ZipInfo(p.replace(os.sep, "/"), (2026, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(p, "rb") as source:
            z.writestr(info, source.read())
    for dirpath, dirs, names in os.walk(os.path.join("DungeonPreflight", "Media")):
        dirs.sort()
        for entry in sorted(names):
            p = os.path.join(dirpath, entry)
            info = zipfile.ZipInfo(p.replace(os.sep, "/"), (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            with open(p, "rb") as source:
                z.writestr(info, source.read())
print("wrote", "DungeonPreflight-%s.zip" % ver, os.path.getsize("DungeonPreflight-%s.zip" % ver), "bytes")
EOF
