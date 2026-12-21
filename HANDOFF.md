# Quest Route — handoff

Read this first. It is the state of the work, not a plan.

## What this is

`QuestRoute` is a **WoW: Forever** addon (client 1.60.1, `## Interface: 16001`) that plans the order to
take and hand in one dungeon's quests — pickups before the door, hand-ins after the run, plus where to
bind the hearthstone — and hands the stops to **Shortest Path Forever** (`ShortestPathForever.API`).

It exists because Dungeon Journal (either one) tells you *which* quests a dungeon has, and SPF can walk
a route, but nothing scheduled the order.

Repo: `/home/pyrho/projects/questroute` (this folder). Install target on the game PC:
`C:\Program Files (x86)\Battle.net\World of Warcraft\_forever_\Interface\AddOns\QuestRoute\`.
Nothing here is ever deployed automatically — the player installs the zip by hand.

## Layout

```
QuestRoute/                 the addon itself (this is what ships)
  QuestRoute.toc            Interface 16001, loads Core, Planner, Data
  Core.lua                  namespace, slash command, aliases, quest-log titles, map helpers
  Planner.lua               stop building, cost matrix, ordering, hearth advice, /qr go|back
  Data.lua                  GENERATED — do not hand-edit (see "Data pipeline")
dev/
  tests/run.lua             19 offline checks, fake client + fake SPF (lua5.1)
  tests/show.lua            prints real plans for BFD + Deadmines (fake SPF metric)
  tests/show_st.lua         prints the Sunken Temple plan
  tests/dbg.lua             scratch debug for one dungeon's records
  tools/build_data.py       foreverdb pages + qdb.json -> Data.lua
  tools/questiedb_extract.lua  QuestieDB Forever files -> qdb.json
  questiedb/                NOT in git: the two upstream QuestieDB data files
```

## Commands that must pass before any release

```sh
cd /home/pyrho/projects/questroute
lua5.1 dev/tests/run.lua                                    # 21 checks, 0 failures
bash /home/pyrho/projects/facteur/tools/harness/foreverrules.sh QuestRoute   # "foreverrules: OK"
```

`foreverrules.sh` is the Facteur repo's static checklist (16001, no Lua 5.2 tokens, no removed globals,
no CLEU, no taint). One WARN is expected: "no InCombatLockdown check" — the addon touches no protected
frame, it only prints and calls SPF.

## Current state (0.4.0)

Working, verified offline only:

- 33 dungeons and raids (ForeverDB's whole index), **526 quest records**, 455 of them carrying a
  QuestieDB quest id.
- Per dungeon: side filter (A/H/both), level filter (required level and quest level ≤ player + 4),
  class-only quests filtered by `UnitClass`, quests already in the log skipped as pickups, quests already
  **finished** skipped entirely via `C_QuestLog.IsQuestFlaggedCompleted(id)`.
- Chain pre-quests: one level deep, resolved from QuestieDB, added as real pickup stops and marked
  `chain=true`, so e.g. Sunken Temple now routes *The Stone Circle* at Marvon before *Into the Depths*,
  and says so when the pre-quest is taken at the same stop and must be finished first.
- Two phases: pickups (entrance always last) then the hand-ins that are not at the same NPC.
- Ordering: nearest-neighbour from several seeds, chain precedence respected, priced with SPF's
  `Estimate` when the API answers, otherwise a crude in-zone fallback that the plan labels as rough.
- The **first leg** is asked as `Estimate("player", nil, nil, …)`, so SPF counts the hearthstone, Astral
  Recall and class teleports in the opening number (a fixed-coordinate origin never does).
- The plan prints the **current hearthstone bind** (`GetBindLocation`, name only) and its cooldown
  (`GetItemCooldown(6948)`), and only recommends a bind at a hand-in hub whose zone the pickup phase
  already visits — i.e. only when binding costs nothing.
- `/qr go` and `/qr back` send `ShortestPathForever.API.NavigateRoute("QuestRoute", stops)`.

**Not verified in the client yet.** Everything above is proven by the offline harness, not by a run in
WoW. First in-game check: `/qr probe` (paste it back), then `/qr bfd`, then `/qr go` and confirm the SPF
tracker literally reads "Stop 1 of N".

## Data pipeline (the part with all the traps)

`Data.lua` is a join of two sources:

1. **ForeverDB dungeon pages** — `https://foreverdb.net/dungeon/<areaid>-<slug>` — client-extracted
   Forever data: quest list per dungeon, giver NPC + zone + coordinates, hand-in NPC, required level,
   class-only flags, entrance point with a `/maps/<uiMapID>` link.
   The site **walls bot fetches** ("Please allow ads" interstitial) — `curl` gets a stub and
   `web_extract` gets the same. A real browser gets through: `browser_exec` with `new_tab` /
   `goto_url` + `document.body.innerText`, and a second pass collecting
   `Array.from(document.querySelectorAll('a[href*="/maps/"]')).map(a => [a.closest('p,li,div').innerText, a.href])`
   which is where the zone-name → **Forever uiMapID** (`14xx`) mapping comes from.
   Inputs live outside the repo at `…/cache/scratch/fdb/` (`<areaid>.txt`, `map_links.json`,
   `all_dungeons.json`, `qdb.json`).
2. **QuestieDB Forever tables** — `https://github.com/Questie/QuestieDB`, `data/Forever/foreverQuestDB.lua`
   and `foreverNpcDB.lua`. Fetch with `dev/tools/fetch_questiedb.sh`.
   **Trap:** `QuestieDB.questData` is *not* serialized binary — it is a Lua source string,
   `assert(loadstring(QDB.questData))()` returns the table. Quest fields are the `questKeys` indices:
   1 name, 2 startedBy `{ {npcIds}, {objectIds}, {itemIds} }`, 3 finishedBy, 4 requiredLevel,
   5 questLevel, 13 preQuestSingle, 17 zoneOrSort. NPC fields: 1 name, 7 spawns `{[areaID]={{x,y},…}}`,
   9 zoneID. 4,244 quests, 10,119 NPCs.

The join:

- `questiedb_extract.lua` → `qdb.json` (quest id → name/level/required/giver NPC/giver zone+coords/pre-names;
  NPC id → name/zone/coords).
- `build_data.py` attaches a quest **id** to each foreverdb record by name (tie-break: level, then giver
  coordinates) and builds an **areaID → uiMapID** map empirically: for a record whose giver is known on
  both sides, `AREA2MAP[qdb zone] = foreverdb mapID`. That is how Tanaris `440 → 1446`,
  Hinterlands `47 → 1425` etc. are learned, without hardcoding Classic area ids.
- Then, for any record whose `p` (prerequisite name) is not in the dungeon's own list, one record is added
  from QuestieDB (`chain=true`) with its giver stop.
- Rebuild: `python3 dev/tools/build_data.py <pages-dir> > QuestRoute/Data.lua` (the pages dir must hold
  the `<areaid>.txt` files, `map_links.json`, `all_dungeons.json` and `qdb.json`).

`Data.lua` schema, per record:
`n` name, `l` quest level, `s` side (A/H/B), `r` required level, `c` class-only, `i` quest id,
`p` prerequisite quest name, `t` take stop `{z=uiMapID,x,y,n=npc}`, `h` hand-in `"same"|"inside"|{z,x,y,n}`,
`chain=true` for a pre-quest added from a chain. Stops and coordinates are 0–100 per zone.

## SPF API facts the code relies on (verified from docs/api.md, v2 minor 18)

- `Estimate(fromMap, fromX, fromY, toMap, toX, toY)` → seconds, or `nil, reason`
  (`combat`/`loading`/`invalid`/`unreachable`). Synchronous, 5 s cache.
  **Only a literal `"player"` origin counts the Hearthstone / Astral Recall / class teleports.**
  `Estimate` called with fixed coordinates never includes them.
- `NavigateRoute(owner, stops, options)` — 1–64 stops `{map,x,y,title,tooltip,z}`; options must be real
  booleans (`tourLine=true`, never `1`) or it answers `nil,"invalid"` with no chat message. Returns
  `false` in combat. Also accepts `questID`, `questIDs`, `handins` (array of quest ids, hides the game's
  own pins), `npc`, `kind`, `hold`, `radius`, `shapes`.
- `EstimateWalks(owner, from, targets, callback, opts)` — many walking costs in one search, same walking
  map only. `PlanRoute(owner, from, to, callback)` — full route with legs, async.
- `Cancel(owner)`, `CurrentStop(owner)`, `ObserveStops(owner, cb)` (arrival callbacks), `JourneyState()`.

## Open work, in order

1. **Window**: the plan is chat-only. A simple scrollable frame with the same rows, a Go button and a
   Back button. Remember: no protected frames, no automation of clicks in combat.
2. Hand-in NPC when ForeverDB does not state one is assumed to be the giver (`h="same"`). Fix by using
   QuestieDB's `finishedBy` (field 3) in the join.
3. Pre-quest chains deeper than one level (`Rhapsody's Kaloo…` style pre-pre-quests) are only named in
   notes. Second-level records are already available from QuestieDB, just not emitted.
4. 71 records have no QuestieDB id (mostly "Quest NNNN" placeholders); they cannot be skipped when done.
5. Custom Forever dungeons with no quest data (Hyjal Summit, Barrow Deeps) sit in the list with empty
   quest tables — harmless, but `/qr hyjal` prints "nothing to route".
6. `GetBindLocation` returns an inn/subzone name, not coordinates, so the bind cannot be priced; the
   addon only compares it loosely against the recommended hub's zone name.

## Pitfalls

- Lua 5.1 only: no `goto`, no `//`, no `_ENV`. Every file starts `local addonName, ns = ...`.
- Never `os`/`io`/`loadfile` inside `QuestRoute/` — the static harness fails on it (that is why the
  harness and the tests live in `dev/`).
- The client's `uiMapID`s are Forever's `14xx`, not Wowhead's Classic zone ids. Only four zone frames
  transform coordinates (Mulgore 215/1412, Eastern Plaguelands 139/1423, Redridge 44/1433,
  Stormwind 1519/1453) per QuestieDB's `EraToForever`; the rest pass through.
- A quest that is a *pre-quest* can be taken at the same stop as the quests it gates; the plan prints that
  as a note because the player must finish it (usually inside the dungeon) before the gated ones unlock.
- `/way` and `NavigateRoute` both fail silently in some states — always check the tracker text rather
  than trusting the return value in a report.

---

## 0.5.0 — the panel (2026-12-21)

- `QuestRoute/UI.lua` (loaded by the toc after Core): a single frame, 440x330, movable, saved in
  `QuestRouteDB.ui.x/.y`. Title = dungeon + level range, then `BEFORE THE DOOR` / `AFTER THE RUN`
  rows, then a grey `Not shown: …` line. Buttons: `Go pickups`, `Go hand-ins`, `Close`; Esc closes.
  `/qr <dungeon>` prints the chat plan *and* opens the panel; `/qr help` lists the panel line.
- Self-contained: it never reads/writes EllesmereUI's settings. If `EllesmereUI.GetThemeColor` exists
  it borrows that colour; otherwise it uses its own quiet palette (bg 0.086/0.094/0.118, border
  0.32/0.29/0.42). Do not add an EllesmereUI dependency without checking that API name on 16001.
- Rows are FontStrings, not buttons — clicking a row does nothing yet (no waypoint without the
  player's consent); `Go pickups` / `Go hand-ins` still call `ns.Go()` / `ns.Back()`.
- Harness: `dev/tests/ui.lua` (fake frame API, 8 checks). `dev/tools/release.sh` runs
  `run.lua` (24) then `ui.lua` (8) then the static rules on the *addon folder*
  (`foreverrules.sh "$ROOT/QuestRoute"`).
- Gotcha hit: the static rules scan every .lua under the folder you pass, so harnesses that use
  `loadfile`/`os.exit` fail rule 02. Keep `dev/tests/` outside the addon folder (it is:
  `dev/tests/`, addon is `QuestRoute/`), and pass the addon folder, not the repo root.
