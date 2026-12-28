# Dungeon Preflight

Dungeon Preflight is a **World of Warcraft: Forever** addon that turns a dungeon's quest list into a
plan: it reads the dungeon's quests from Exehn's DungeonJournal, checks your character's live state,
prices the currently actionable steps with its own travel-cost engine, and lays them out as a
pickup / hand-in route in a side panel with an interactive world map and a compact HUD.

> **Status: experimental.** The addon is under active development. Dungeon quests are read from the
> installed journal at runtime, and the offline test suite covers the planner, panel, HUD and travel
> engine, but the in-game experience is still being verified dungeon by dungeon. Run `/dp probe`
> and include the output if you hit a problem.

## Screenshots

![Dungeon Preflight main panel: a planned route for The Deadmines with the stop list on the left and the world route map on the right](docs/screenshots/main-panel.png)

*Main panel: planned route with numbered stops, travel legs and actions, a hearthstone hint, and the
world map with the route plotted.*

| HUD: next step | HUD: map view |
| --- | --- |
| ![HUD showing the next step, its title, objective lines and PathLab ETA](docs/screenshots/hud.png) | ![HUD expanded into a zoomed map with the player and the next goal in view](docs/screenshots/hud-map.png) |

## Features

- **Journal-driven.** Reads quest chains, prerequisites, objectives, turn-ins, in-dungeon steps and
  journal warnings for the selected dungeon straight from DungeonJournal. No journal data is
  bundled and DungeonJournal is never modified.
- **Character-aware planning.** Your level, faction, class, position and quest log decide which
  steps are actionable right now. Completed quests, locked future steps, in-progress quests,
  inside-only and item steps are all listed separately — never silently dropped and never invented
  as stops.
- **Own travel-cost engine.** Prices every stop-to-stop hop using known faction flight paths,
  boats, zeppelins, tram, lifts, portals, class teleports and your hearthstone bind, plus baked walk
  times between docks, flight masters and portals. For up to 12 stops the ordering is the exact
  optimum over these estimates; beyond that a greedy heuristic is used. No other navigation or
  estimator addon is required.
- **Route panel.** A two-column panel with:
  - **Done**, **Next** (numbered stops as cards with travel legs and actions; hovering a card
    highlights the hop on the map) and **Locked** future steps;
  - in-progress quests, inside-only steps, item steps and warnings;
  - a zoomable, pannable world-map overview with client map artwork, numbered stops, route lines,
    travel-mode markers, locked-step dots and your position when the plan was priced;
  - pricing progress while routes are calculated, and automatic replanning as quests progress.
- **HUD.** A small movable frame showing the current step (or the next stop in the plan) with its
  NPC, location and actions, plus PathLab's ETA when a goal is active. Its header has three icon
  buttons: **target marker** tags the current step's quest NPC with a Star target marker
  (right-click clears it), the **map** icon expands the HUD into a zoomed map of your position and
  next goal, and the **panel** icon opens the main panel. Place it in EllesmereUI Unlock Mode or
  Blizzard's Edit Mode.
- **Optional navigation handoff.** With **PathLab** installed, Dungeon Preflight sends one goal per
  stop and advances on arrival. Without PathLab it drops a native map pin on each stop, advances
  when you come near, and clears the pin on finish or cancel.
- **Optional EllesmereUI skinning.** When EllesmereUI is installed the panel and HUD follow the
  active EUI theme (font, accent colour, window styling); without it they fall back to a flat dark
  style in an accent colour.

## Requirements

| Addon | Required | Notes |
| --- | --- | --- |
| World of Warcraft: Forever | yes | Built for the Forever client (Interface `16001`). |
| Exehn's DungeonJournal (`ForeverDungeonJournal`) | yes | Dungeon Preflight adds a **Dungeon Preflight** logo button to DungeonJournal (in the Quests panel's route slot on DJ 4.0.x, or beside **TRACK** / the journal header on older builds) and reads its dungeon data at runtime. The journal's Lua tables are internal, so a different journal version may need an adapter update. |
| PathLab (`PathlabAPI` v3+) | no | Used for per-stop navigation when installed. |
| EllesmereUI | no | Enables theme-aware skinning. |

## Installation

1. Download the latest `DungeonPreflight-*.zip` from the releases page.
2. Extract it into your Forever AddOns folder so the path looks like:

   ```
   ...\World of Warcraft\_forever_\Interface\AddOns\DungeonPreflight\DungeonPreflight.toc
   ```

   The folder must be named `DungeonPreflight`; the zip already contains that folder.
3. Restart the game client, or `/reload` if you are already logged in.

**Upgrading from the old QuestRoute name (pre-0.8.61):** move the old `AddOns\QuestRoute\` folder
out of `AddOns`, then install `DungeonPreflight` as above. To keep your saved selection, HUD
position and plan, copy `WTF\Account\<account>\SavedVariables\QuestRoute.lua` to
`DungeonPreflight.lua` in the same folder before logging in; its saved variables are migrated once
and the old file is then ignored.

## Usage

Open the panel with `/dp`, or open any dungeon in DungeonJournal and click the **Dungeon Preflight**
logo button to select that dungeon and open the panel. Press **Plan pickups** in the panel to build its
route. Selecting a different dungeon cancels any active Dungeon Preflight journey and clears the
current plan.

After `/reload` or relogging, the panel restores the saved preview only and never starts a journey
automatically: press **Go pickups** to send the route again. A PathLab goal or map pin already on the
client is left untouched on load; pressing **Go pickups** takes it over intentionally. Saved previews
are per character. On upgrade, an old account-wide preview is left unused and untouched in
SavedVariables: press **Plan pickups** once to rebuild the preview.

The panel lists, for the selected dungeon:

- **Done** — completed quests (collapsible),
- **Next** — route stops in priced order: numbered cards with `NPC - Zone x,y` titles, travel legs
  and actions. Hovering a card highlights the matching part of the route on the map,
- **Locked** — future steps that unlock as quests progress,
- plus sections for in-progress quests without a routable stop, inside-only steps, item steps and
  journal warnings.

If no dungeon is selected, or a selected dungeon has no plan yet, the panel shows a centred prompt
with a single call-to-action (`Open Dungeon Journal` or `Plan pickups`) instead of the two-column
layout.

### Panel buttons

| Button | What it does |
| --- | --- |
| **Plan pickups** | Price the actionable pickup steps and build the route. |
| **Go pickups** | Start the calculated pickup journey (PathLab goal, or native map pins). |
| **Go hand-ins** | Recalculate and start completed outside hand-ins from your current position. |
| **Cancel journey** | Cancel only Dungeon Preflight's active goal / pins. |

The route buttons lock while routes are being priced. "Pickups" includes current actionable
prerequisite objectives and hand-ins when a trustworthy outside point is known.

### Slash commands

| Command | Description |
| --- | --- |
| `/dp` | Open the Dungeon Preflight panel. |
| `/dp st` | Plan Sunken Temple pickups (shortcut; keeps an explicit journal selection if one exists). |
| `/dp go` | Start the calculated pickup journey. |
| `/dp back` | Replan and start completed hand-ins. |
| `/dp probe` | Print client and addon capabilities — include this in bug reports. |
| `/dp clear` | Cancel the Dungeon Preflight journey. |

`/dungeonpreflight` is the long form; `/qr` and `/questroute` remain as legacy aliases.

### Map controls

- Mouse wheel: zoom (anchored at the cursor)
- Left-click drag: pan
- Double-click: reset the view
- In the map-only HUD window: Ctrl + mouse wheel resizes the window

## How the estimates work

The travel engine (`DungeonPreflight/Travel/Engine.lua`) computes directed estimates between stops
from vendored game data:

- flights are gated by faction (and by known flight nodes when available),
- boats, zeppelins, tram and lifts wait half their period,
- walking uses baked running yards between fixed places and straight lines elsewhere,
- class teleports, portals, hearthstone bind and other modes are priced with their constraints.

These are **ordering estimates from an offline travel model**, not a guaranteed fastest route.
Later legs do not model future hearthstone cooldowns. Unknown gates, unknown objective locations and
inside/item steps are shown in the panel rather than guessed. If map data is unavailable the planner
falls back to a rough zone-distance heuristic.

## Data and credits

- Dungeon quest data is read at runtime from the installed DungeonJournal; none of it is bundled.
- Travel data in `DungeonPreflight/Travel/*.lua` is vendored from
  [Shortest Path Forever](https://github.com/cjber/shortest-path-forever) (GPL-3.0-or-later, author
  cjber) at commit `830175abb5889d22cfb0763164309934eb2ef737`. Details and upstream data sources
  (wago.tools DB2 exports, CMaNGOS classic-db, InFlight) are listed in
  [`THIRD_PARTY.md`](THIRD_PARTY.md).
- Dungeon Preflight is released under the **GNU General Public License v3.0** (GPL-3.0) — see
  [`LICENSE`](LICENSE). The vendored travel data is GPL-3.0-or-later and is used here under GPLv3.

## Development

The addon source lives in `DungeonPreflight/`; an offline Lua 5.1 test harness lives in
`dev/tests/`. The suites stub the game client and run without WoW:

```bash
lua5.1 dev/tests/sunken_ui.lua      # panel, empty states, map and HUD-adjacent UI logic
lua5.1 dev/tests/hud.lua            # HUD layout and map-only mode
lua5.1 dev/tests/travel_engine.lua  # travel-cost engine
# see dev/tests/ for the full list of suites

bash dev/tools/release.sh           # run the checks and build DungeonPreflight-<version>.zip
```

Pushing a `v*` tag (for example `v0.8.64-dev`) runs `.github/workflows/release.yml`, which re-runs
the suites, publishes a GitHub Release with the installable zip attached, and — when the repository
secret `CURSEFORGE_TOKEN` is set — uploads the same zip to CurseForge as a file for the project named
by `## X-Curse-Project-ID:` in the toc (WoW Forever 1.60.1, required dependency DungeonJournal;
`-dev` builds upload as Beta, override with the `CF_RELEASE_TYPE` repository variable set to
`alpha`, `beta` or `release`).

Offline tests do not replace checking a change in the game client. `HANDOFF.md` tracks release
notes and pending in-game verification steps.

## Disclaimer

This is a fan-made addon and is not affiliated with or endorsed by Blizzard Entertainment, Exehn,
PathLab, EllesmereUI or Shortest Path Forever. World of Warcraft is a trademark of Blizzard
Entertainment. Use at your own risk and follow the game's terms of service.
