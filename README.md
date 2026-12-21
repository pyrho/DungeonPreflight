# Quest Route (0.5.0)

Plans the fastest order for one dungeon's quests — pickups before the door, hand-ins after the run,
plus where to bind your hearthstone — and hands the stops to **Shortest Path Forever** so the arrow
walks you through them.

Dungeon Journal (either one) tells you *which* quests a dungeon has. This tells you the *order*.

## Install

Unzip so this path exists:

```
...\_forever_\Interface\AddOns\QuestRoute\QuestRoute.toc
```

Restart the client if the folder does not show up, then `/reload`.

## Use

| command | what it does |
|---|---|
| `/qr <dungeon>` | print the plan — every dungeon and raid ForeverDB lists, by name or short name: `bfd`, `wc`, `dm`, `sfk`, `stockade`, `gnomer`, `rfk`, `sm`, `rfd`, `ulda`, `zf`, `mara`, `st`, `brd`, `brs`, `scholo`, `strat`, `mc`, `bwl`, `zg`, `ony`, `aq20`, `aq40`, `naxx`, `rfc`, `hot`, `rol`, `dalaran`, `hyjal`, `barrow` |
| `/qr go` | send the pickup stops to Shortest Path (out of combat) |
| `/qr back` | send the hand-in stops after the run |
| `/qr list` | dungeons with data |
| `/qr probe` | what the planner can see — paste this back if something looks wrong |
| `/qr clear` | cancel the Quest Route journey |

A plan looks like:

```
Quest Route  Deadmines  level 17-26 (7 quests for your level and side)
Before the door (17m28s travel):
  1. Wilder Thistlenettle - Stormwind City 70,41 -- take Collecting Memories, Oh Brother...
  2. Shoni the Shilent - Stormwind City 63,34 -- take Underground Assault
  ...
  6. Westfall 38,78 -- dungeon entrance
After the run (7m24s travel):
  7. Alba Fairmoon - Westfall 39,84 -- hand in Destruction in Deadmines
  8. Baros Alexston - Stormwind City 58,48 -- hand in The Unsent Letter
Hearthstone bind it in Stormwind City while you are picking up there: the run leaves you 7m from that hand-in.
```

## How the route is worked out

- **Travel times are Shortest Path Forever's own estimates** (`ShortestPathForever.API.Estimate`) — flights,
  boats, zeppelins, the tram and portals are already in the numbers. No SPF API means a rough fallback that
  says so.
- **Order**: nearest-neighbour from where you stand, tried from several starting stops; a quest that needs an
  earlier quest's giver first is never placed before it. The dungeon entrance is always the last pickup stop.
- **Two phases on purpose**: pickups → entrance, then (after the run) the hand-ins that are not at the same NPC.
- **Hearthstone**: it prints your current bind and its cooldown, and only recommends binding somewhere when your
  route already passes that hub (so the bind is free) and the run leaves you far from the matching hand-in.
- Quests already in your quest log are not planned as pickups; quests you have already **finished** are
  dropped entirely (QuestieDB quest ids + `C_QuestLog.IsQuestFlaggedCompleted`); class-only quests for
  other classes, the other faction's quests and quests above your level are filtered out.
- **Chain pre-quests** are routed too: if a dungeon quest needs an earlier quest first, its giver becomes a
  stop of its own (marked `(chain)`), and when it sits at the same NPC as the quest it gates the plan says
  so — those have to be finished before the gated ones unlock.

## Data

`Data.lua` is generated from **foreverdb.net** dungeon pages (client-extracted Forever data, checked
2026-12-21): 33 dungeons and raids, 482 quest records — quest name, level, side, required level,
prerequisite, giver with zone + coordinates, hand-in NPC. The dungeon list is read from
`all_dungeons.json` (the site's index), so a new dungeon is one fetch and one rebuild.
Coordinates are 0–100 per zone and the map is the Forever `uiMapID` (`Westfall` = 1436, `Ashenvale` = 1440 …).
Regenerate with `python3 dev/tools/build_data.py <pages-dir>`.

## Known limits

- The bind point has no coordinates in the client API, so the recommendation cannot price the hearth leg itself -
  it compares names loosely and leaves the call to you.
- The plan now prints a `Not shown` line for every quest left out and why (faction, level, class), so a
  missing quest can be diagnosed without guessing.
- Hand-in NPC is "same as the giver" when ForeverDB does not state one; the ones stated are used.
- Chains deeper than one level are only named in notes, not routed.
- 71 records have no quest id (placeholder quests), so they cannot be skipped when already done.
- No window yet: chat output, `/qr go`, `/qr back`.
- Everything is verified offline (21 checks + the static Forever harness); nothing has run in the client yet.

See `HANDOFF.md` for the data pipeline, the traps and the open work.