#!/bin/bash
# Gate and build the installable zip. Nothing is deployed from here.
set -eu
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
ver=$(grep -m1 '^## Version:' QuestRoute/QuestRoute.toc | sed 's/.*: *//')
echo "== checks"
lua5.1 dev/tests/run.lua | tail -1
lua5.1 dev/tests/ui.lua | tail -1
bash /home/pyrho/projects/facteur/tools/harness/foreverrules.sh QuestRoute | tail -1
echo "== zip $ver"
rm -f "QuestRoute-$ver.zip"
python3 - "$ver" <<'EOF'
import os, sys, zipfile
ver = sys.argv[1]
with zipfile.ZipFile("QuestRoute-%s.zip" % ver, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _dirs, files in os.walk("QuestRoute"):
        for f in files:
            p = os.path.join(root, f)
            z.write(p, p)
print("wrote", "QuestRoute-%s.zip" % ver, os.path.getsize("QuestRoute-%s.zip" % ver), "bytes")
EOF
