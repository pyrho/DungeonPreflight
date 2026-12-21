#!/bin/bash
# Fetch the QuestieDB Forever data the join needs (never committed: upstream GPLv3 data).
set -eu
D="$(cd "$(dirname "$0")/.." && pwd)/questiedb"
mkdir -p "$D"
BASE=https://raw.githubusercontent.com/Questie/QuestieDB/master/data/Forever
for f in foreverQuestDB.lua foreverNpcDB.lua; do
  echo "fetch $f"
  curl -sfL -o "$D/$f" "$BASE/$f"
done
echo "extract qdb.json"
(cd "$D" && lua5.1 ../tools/questiedb_extract.lua . > qdb.json)
python3 -c "import json,sys; d=json.load(open('$D/qdb.json')); print('quests',len(d['quests']),'npcs',len(d['npcs']))"
