# DungeonPreflight 0.8.58-dev — DungeonJournal companion for every journal dungeon

**Experimental.** This build reads the installed Exehn DungeonJournal, evaluates your live quest
state for the selected dungeon, and prices the currently actionable steps with its own travel-cost
engine (built on vendored Shortest Path Forever data, see THIRD_PARTY.md). It has been probed in the game client for Sunken Temple (probe + priced plan); the
panel, DungeonJournal header button and other dungeons are covered by offline tests only until probed.
When EllesmereUI is installed the panel registers with its Skinning API and follows your
EUI theme (font, accent colour, shell, buttons); without it, it falls back to a flat dark
style in the EUI accent colour.

## Requirements and data

- Exehn's DungeonJournal (`ForeverDungeonJournal` folder), tested offline against public
  Forever 3.0.14. Its Lua tables are internal, not a documented public API; another version
  may need an adapter update.
- **PathLab** (`PathlabAPI` version 3 or later) is optional and used when installed: DungeonPreflight
  sends PathLab one goal per stop (`SetGoal` with owner "DungeonPreflight", hold), advances on its
  "arrived" event and clears the goal on cancel/finish. **Without PathLab** DungeonPreflight sets a
  native map pin per stop (`C_Map.SetUserWaypoint`), advances when you come near the stop and
  clears the pin on cancel/finish — no navigation addon is needed.
- **No SPF or other estimator addon is needed**: DungeonPreflight prices every stop pair itself
  (`DungeonPreflight/Travel/Engine.lua`): known faction flight paths, boats, zeppelins, tram, lifts,
  portals, class teleports and hearthstone bind, plus baked walk times between docks, flight
  masters and portals. The data (`DungeonPreflight/Travel/*.lua`) is vendored from Shortest Path
  Forever (GPL-3.0-or-later) and DungeonPreflight is released under GPL-3.0-or-later
  (`LICENSE`, `THIRD_PARTY.md`). Without C_Map or the data the estimate falls back to a
  zone-distance heuristic (rough ordering).
- Dungeon quests, chain steps and their locations are read from the installed journal at
  runtime for the selected dungeon. Neither DungeonJournal code nor its authored data/notes
  is bundled. QuestieDB is optional and is not used by this build.
- DungeonPreflight adds a **DungeonPreflight** button to DungeonJournal's dungeon header (right of its
  Route button). Clicking it selects that dungeon here and opens this panel for it. Switching
  dungeons that way cancels any active DungeonPreflight journey and clears the plan.
- Player level, faction, class, current position and the quest log determine currently
  actionable steps. The route is the actionable frontier, not the complete pre-dungeon
  journey: steps unlock as quests progress and automatic replanning follows. Unknown gates,
  objective locations, and inside/item steps are shown in the panel, never invented as stops.
- The engine estimates are offline travel-model figures: flights are gated by faction (and
  by known flight nodes when available), boats/zeppelins/tram/lifts wait half their period,
  walking uses baked yards between fixed places and straight lines elsewhere. They are
  ordering estimates, not a guaranteed fastest route. Later fixed-origin legs do not model
  future hearth cooldowns. For up to 12 stops the ordering is the exact optimum over the
  engine's directed estimates; beyond that a greedy heuristic is used.

## Install on the Windows game PC

The addon was called QuestRoute up to 0.8.60-dev. Move the old
`...\_forever_\Interface\AddOns\QuestRoute\` folder out of `AddOns`, then unzip
`DungeonPreflight-<ver>.zip` into `...\_forever_\Interface\AddOns\` so the folder is
`AddOns\DungeonPreflight\`. Restart the client. Do not change DungeonJournal.

To keep the selected dungeon, HUD position and saved plan, copy
`WTF\Account\<account>\SavedVariables\QuestRoute.lua` to `DungeonPreflight.lua` before
starting (the old global `QuestRouteDB` is migrated once into `DungeonPreflightDB` and then
dropped). Skip the copy to start fresh; nothing else reads the old file.

## Use

Stand still outside combat and open `/dp` — or open any dungeon in DungeonJournal and click
its **DungeonPreflight** header button. The panel shows, for the selected dungeon:

- a step list in three sections: **Done** (completed quests as muted lines with small
  grey bullets), **Next** (route stops as cards in priced order — soft ground, accent bar,
  `N · NPC - Zone coords` title, then the hop's travel legs and actions as glyph lines;
  hovering a card highlights its journey part on the map; while pricing runs, a loader
  with phase and counts shows and no steps are displayed until pricing finishes), and
  **Future** (locked steps continuing the numbering, as muted cards),
- in-progress quests with no routable stop, inside-only steps, item steps, and journal
  warnings,
- a single world map overview (client map artwork for the top-level world map, so both
  continents are visible, in a wide panel whose map canvas is sized to the artwork's aspect
  ratio (scroll-wheel zooms, left-drag pans, double-click resets the view); stops plotted through their zone rects on it, directly or composed
  via their continent rect): numbered dots are stops in route order joined by a route line,
  flight-master, ferry-dock and hearthstone icons mark the travel legs' endpoints,
  dim dots are locked future takes, a white dot marks your position when the plan was priced.
  Stops under a different top-level map are listed under the map, never plotted at invented
  positions. Panel background is solid at 90% opacity with a thin 1px accent border.

Press **Plan pickups** to price the route, read it, then **Go pickups** to send it to PathLab.
After the run, **Go hand-ins** recalculates completed outside hand-ins from your current
position. **Cancel journey** cancels only DungeonPreflight's PathLab goal. The label 'pickups'
includes current actionable prerequisite objectives and hand-ins when a trustworthy outside
point is known.

The **HUD** (small movable frame, shown whenever a plan or active journey exists) shows the
current step — `STEP i/n` while the PathLab journey runs (the routing facade's current stop),
`NEXT 1/n` for a priced preview — with the step's NPC, zone/coords and actions, plus PathLab's
ETA to that goal (`PathlabAPI.GetGoal().seconds` while the goal is DungeonPreflight's: planning, no
route, arrived, or the live countdown). No PathLab goal means a dash, never an invented ETA.
Its header carries two EUI micromenu icon buttons: the **map** icon expands the HUD itself with
the world map art zoomed so your current position (white dot) and the next goal (accent dot) are
both in view; the **quests** icon opens the main DungeonPreflight panel. Place it in **EllesmereUI
Unlock Mode** (element `Dungeon Preflight HUD`, group `DungeonPreflight`); without the EUI unlock API, open
Blizzard's Edit Mode and drag the HUD. Position is saved in `DungeonPreflightDB.hudPos`. Styled like EllesmereUI's own quest tracker: flat near-black
translucent fill (0.035 at 0.60) with no border, a 1px accent line under the header row, accent
header text and bare-text `Map` toggle (13px), dim-white ETA (11px, `ETA 0.5/0.85` alpha), golden
step title (#FFE878, 13px), white `- ` objective lines (11px, indented 10px), EUI `questTracker`
font + outline/shadow.

## Verification

Host tests cover a synthetic DJ schema, chain ordering (choice/breadcrumb/item steps),
quest state, the panel render and dungeon switching, stale snapshots, the own travel engine (dev/tests/travel_engine.lua, travel_data.lua) and the PathLab goal chain (dev/tests/pathlab_nav.lua).
An offline smoke test also loaded the published DungeonJournal 3.0.14 data under stubbed
client APIs. Neither proves the installed journal, a journey, or the panel in game.
First run `/dp probe`, then **Plan pickups**, and paste the output. Do not follow a route
until checked.
