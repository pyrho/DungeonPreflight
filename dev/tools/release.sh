#!/bin/bash
# Gate and build the installable zip. Nothing is deployed from here.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
ver=$(grep -m1 '^## Version:' QuestRoute/QuestRoute.toc | sed 's/.*: *//')
echo "== checks"
lua5.1 dev/tests/run.lua | tail -1
lua5.1 dev/tests/ui.lua | tail -1
lua5.1 dev/tests/travel_contract.lua | tail -1
lua5.1 dev/tests/live_route.lua | tail -1
lua5.1 dev/tests/sunken_source.lua | tail -1
lua5.1 dev/tests/journal_data.lua | tail -1
lua5.1 dev/tests/chain_planner.lua | tail -1
lua5.1 dev/tests/character_state.lua | tail -1
lua5.1 dev/tests/journal_flow.lua | tail -1
lua5.1 dev/tests/auto_replan.lua | tail -1
lua5.1 dev/tests/auto_flow.lua | tail -1
lua5.1 dev/tests/sunken_ui.lua | tail -1
lua5.1 dev/tests/hud.lua | tail -1
lua5.1 dev/tests/hearth_hint.lua | tail -1
lua5.1 dev/tests/pathlab_nav.lua | tail -1
lua5.1 dev/tests/travel_data.lua | tail -1
lua5.1 dev/tests/travel_engine.lua | tail -1
lua5.1 dev/tests/travel_context.lua | tail -1
for f in QuestRoute/*.lua QuestRoute/Travel/*.lua dev/tests/*.lua; do luac5.1 -p "$f"; done
bash /home/pyrho/projects/facteur/tools/harness/foreverrules.sh QuestRoute | tail -1
echo "== zip $ver"
rm -f "QuestRoute-$ver.zip"
python3 - "$ver" <<'EOF'
import os, sys, zipfile
ver = sys.argv[1]
with zipfile.ZipFile("QuestRoute-%s.zip" % ver, "w", zipfile.ZIP_DEFLATED) as z:
    with open("QuestRoute/QuestRoute.toc", encoding="utf-8") as toc:
        files = [line.strip() for line in toc if line.strip() and not line.startswith("#")]
    files = ["QuestRoute.toc"] + files
    for f in files:
        p = os.path.join("QuestRoute", f.replace("\\", "/"))
        info = zipfile.ZipInfo(p.replace(os.sep, "/"), (2026, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(p, "rb") as source:
            z.writestr(info, source.read())
print("wrote", "QuestRoute-%s.zip" % ver, os.path.getsize("QuestRoute-%s.zip" % ver), "bytes")
EOF
