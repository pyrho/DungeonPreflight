# QuestRoute 0.8.1-dev — DungeonJournal companion for every journal dungeon

**Experimental.** This build reads the installed Exehn DungeonJournal, evaluates your live quest
state for the selected dungeon, and prices the currently actionable steps with Shortest Path
Forever. It has been probed in the game client for Sunken Temple (probe + priced plan); the
panel, DungeonJournal header button and other dungeons are covered by offline tests only until probed.
When EllesmereUI is installed the panel registers with its Skinning API and follows your
EUI theme (font, accent colour, shell, buttons); without it, it falls back to a flat dark
style in the EUI accent colour.

## Requirements and data

- Exehn's DungeonJournal (`ForeverDungeonJournal` folder), tested offline against public
  Forever 3.0.14. Its Lua tables are internal, not a documented public API; another version
  may need an adapter update.
- **PathLab** (`PathlabAPI` version 3 or later) routes every journey: QuestRoute sends PathLab
  one goal per stop (`SetGoal` with owner "QuestRoute", hold), advances on its "arrived" event and
  clears the goal on cancel/finish. PathLab is required to press Go.
- **Shortest Path Forever** API 2.13+ is used only as the hidden cost oracle: its `Estimate`
  prices every stop pair for the ordering and ETAs, its `PlanRoute` draws the preview travel
  legs. QuestRoute never calls SPF's `NavigateRoute`, so SPF shows no tracker or route. Without
  SPF the estimate falls back to a zone-distance heuristic (rough ordering).
- Dungeon quests, chain steps and their locations are read from the installed journal at
  runtime for the selected dungeon. Neither DungeonJournal code nor its authored data/notes
  is bundled. QuestieDB is optional and is not used by this build.
- QuestRoute adds a **QuestRoute** button to DungeonJournal's dungeon header (right of its
  Route button). Clicking it selects that dungeon here and opens this panel for it. Switching
  dungeons that way cancels any active QuestRoute journey and clears the plan.
- Player level, faction, class, current position and the quest log determine currently
  actionable steps. The route is the actionable frontier, not the complete pre-dungeon
  journey: steps unlock as quests progress and automatic replanning follows. Unknown gates,
  objective locations, and inside/item steps are shown in the panel, never invented as stops.
- SPF's live-origin estimate reflects its current knowledge of travel and its enabled/
  available teleports. Transient loading/combat refusals are retried for up to 10 seconds. Later fixed-origin legs do not model future hearth cooldowns. For
  up to 12 stops the ordering is the exact optimum over SPF's directed estimates; beyond
  that a greedy heuristic is used.

## Install on the Windows game PC

Back up the existing `...\_forever_\Interface\AddOns\QuestRoute\` folder **outside** `AddOns`,
e.g. `...\_forever_\Interface\QuestRoute.bak`, then replace it with `QuestRoute` from
`QuestRoute-0.8.1-dev.zip`. Do not change SavedVariables or DungeonJournal. Restart the client.

## Use

Stand still outside combat and open `/qr` — or open any dungeon in DungeonJournal and click
its **QuestRoute** header button. The panel shows, for the selected dungeon:

- a step list in three sections: **Done** (completed quests as muted lines with small
  grey bullets), **Next** (route stops as cards in SPF order — soft ground, accent bar,
  `N · NPC - Zone coords` title, then the hop's travel legs and actions as glyph lines;
  hovering a card highlights its journey part on the map; while SPF pricing runs, a loader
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
position. **Cancel journey** cancels only QuestRoute's PathLab goal. The label 'pickups'
includes current actionable prerequisite objectives and hand-ins when a trustworthy outside
point is known.

## Verification

Host tests cover a synthetic DJ schema, chain ordering (choice/breadcrumb/item steps),
quest state, the panel render and dungeon switching, stale snapshots, SPF estimate delegation and the PathLab goal chain (dev/tests/pathlab_nav.lua).
An offline smoke test also loaded the published DungeonJournal 3.0.14 data under stubbed
client APIs. Neither proves the installed journal, a journey, or the panel in game.
First run `/qr probe`, then **Plan pickups**, and paste the output. Do not follow a route
until checked.
