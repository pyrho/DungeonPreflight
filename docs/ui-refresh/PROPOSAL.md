# Dungeon Preflight — UI refresh proposal: “Nightglass”

Branch: `feat/ui-refresh-proposal` (from `master` @ 0.8.82-dev, 2026-12-26)
Status: **design proposal only** — HTML/CSS mockups and this spec. No addon Lua is changed
in this branch yet. Open `mockup.html` in a browser, or read the rendered PNGs in `screens/`.

Provenance: layout numbers, colours, strings and behaviour come from the checked-out
`DungeonPreflight/SunkenUI.lua` and `Hud.lua` (0.8.82-dev). The mockup's accent
(`#6FDCF0`) was sampled from the player's live 0.8.82-dev screenshot
(`docs/screenshots/main-panel.png`); in game every accent stays driven by EllesmereUI.
Nothing here is client-verified — it is a drawing to approve before any Lua is written.

## Why

The current panel is clean but flat: square plates, one type size for nearly everything,
a single `·`-joined status line, cards that read as stacked grey boxes, thin route lines
that get lost on bright parchment, and a map with no visible controls (zoom is wheel-only
and the legend is a line of text). The HUD is a translucent strip with no progress signal.

Nightglass is a visual-language change, not a new workflow: same buttons, same copy,
same sections, same route semantics. It adds depth (layered glass, soft edges, glow),
hierarchy (a small type ramp, status chips, one loud element per state) and a little
motion.

## Screens

| File | Screen |
|---|---|
| `screens/08-before-after.png` | **Start here** — live 0.8.82-dev screenshots beside the mockup |
| `screens/01-panel-plan.png` | Panel, planned route (between runs) |
| `screens/02-panel-journey.png` | Panel, journey running (current card, header progress, NOW badge) |
| `screens/03-hero-no-dungeon.png` | Empty state: no dungeon selected |
| `screens/04-hero-no-plan.png` | Empty state: dungeon picked, no plan yet |
| `screens/05-hud.png` | HUD collapsed (NEXT and STEP) and map-expanded |
| `screens/06-map-only.png` | Minimized (map-only) window |
| `screens/07-design-kit.png` | Palette, type ramp, components, motion, build cost |

Rebuild the PNGs: `bash docs/ui-refresh/render.sh` (needs `chromium` and a Python with
Pillow — pass it as `PY=...`). `mockup.html` is the single source for 01–07;
`before-after.html` composes the old screenshots with `crops.py` output.

Note: the map art in the mockups is the player's own screenshot with the old markers
painted out (the addon draws the real map art at runtime; the mockup needs a clean plate).

## What changes

### 1. Shell (panel)
- Rounded 12 px shell with a 1 px light inner edge, soft drop shadow, and a 2 px accent
  gradient along the top edge (signature line). Header lifts off the body with a fading
  accent hairline.
- Header: 36 px logo tile with an accent ring and glow, 9.5 px letter-spaced
  `DUNGEON PREFLIGHT` kicker, **21 px** dungeon title in white (today the 15 px title is
  the only accent text and reads small under the brand caption). Window buttons stay the
  same three drawn-glyph 26 px buttons, now rounded.
- The `·`-joined status line becomes **chips** (22 px pills, 10.5 px): accent ETA chip
  with a clock glyph, `4 stops`, `14 locked`, green `2 done`, faint `3 unavailable`.
  Same content rules as today: zero counts dropped, singular `1 stop`, `Planning…` while
  pricing, owned-PathLab ETA only, free-text `Current: Stop N — <npc>` becomes the first,
  accent chip during a journey.
- While a journey runs, a 2 px progress bar sits on the header hairline with tick marks
  at each stop and a fill up to the current stop (today there is no progress readout
  outside the step text).

### 2. Route column
- **Timeline rail**: a 2 px accent rail runs behind the cards at the medallion centre,
  with a chevron in each gap — the column reads as an ordered route, not a list.
- **Cards** become rounded 8 px glass with a 1 px edge, a top-to-bottom gradient wash and
  a small drop shadow; the live card gets an accent-tinted wash, a 1 px accent edge, a
  glowing 3 px left rail and a pulse behind its medallion. During a journey the current
  card also carries a `NOW` pill.
- **Stop card anatomy**: 26 px medallion (accent fill + dark numeral on the live stop,
  near-black disc + white numeral elsewhere, portrait-mask turned as today), title
  13.5 px bold, and the location on **its own meta line** (`Stormwind City · 70.3, 40.8`)
  instead of being glued to the title with ` - `.
- **Travel legs**: 16 px rounded mode-glyph tile, 11 px muted text, duration as a right-
  aligned pill (`52s`) instead of ` (52s)`. Objective lines keep white 12 px with an
  accent bullet; carried done-substeps stay dim.
- **Section headers**: 10 px letter-spaced uppercase label + coloured glyph, count as its
  own pill, and a rule that fades out to the right. `DONE` is green, `NEXT` accent,
  `LOCKED`/muted grey, `IN PROGRESS`/`ITEM STEPS`/`WARNINGS` amber. `DONE` keeps the
  collapse toggle (`▾`/`▸`).
- **Hearthstone hint** becomes a tinted tip card with a hearth icon, a `SAVES 6m 55s`
  metric pill and a faint last line for the current bind — same hint text, scannable.
- **Scroll**: list edges fade into the panel and a 3 px accent-tinted thumb replaces the
  chunky default bar.
- Inset groups (in progress, inside, warnings) stay insets, now rounded with a 3 px rail
  and the same amber/slate tones.

### 3. Map column
- Map card: rounded 10 px, 1 px accent edge, **vignette** (radial + top/bottom fade) so
  the parchment does not glare against the panel.
- Title becomes a frosted pill: `● EASTERN KINGDOMS · ROUTE OVERVIEW` (10 px, spaced).
- **Zoom toolbar** bottom-right: glass `−`, `reset`, `+` buttons and a `100%` readout.
  New controls wired to the existing zoom/reset functions — the biggest usability win
  in the refresh, not just paint.
- **Legend** becomes chips with drawn line swatches (solid accent = flight, thin =
  walk, dashed amber = boat/tram, dotted violet = portal, grey = locked); the wheel/drag
  hint sits under it in faint text.
- Route strokes get a **dark under-stroke** (≈ 7 px at 45 % black) under every mode line
  so walk/flight/portal read on the bright map art; legs already walked dim to green
  dashes and the live hop stays bright accent.
- Stop badges 26 px with bevel ring and shadow; the live stop has an accent halo, the
  `NOW` tag sits under it, and the player marker gets a dark disc, soft glow and a `YOU`
  pill offset clear of the badges (today `you` text collides with stop 1/2 in the live UI).

### 4. Footer
- 40 px footer bar with a hairline top; 30 px buttons (`primary` / `outline` / `quiet` /
  `danger`), 7 px radius. The primary keeps the **approved** dark accent-wash plate with a
  white label and adds a 1 px accent edge + glow; `Go pickups` gets a small play glyph.
  `Cancel journey` stays alone on the right; the three route actions still lock out while
  pricing.

### 5. Empty states
- Same copy, same single CTA. Centred crest (64 px logo tile with accent ring + halo),
  kicker, 26 px title, 12.5 px body, 36 px primary CTA. A faint dashed route motif with
  three dots sits behind the block (accent at ~14 %) so the empty panel still feels drawn.
- No status chips, no footer, no map column in hero mode — the 0.8.82 contract holds.

### 6. Map-only (minimized)
- Rounded map card with a 32 px drag strip: grip dots, `DUNGEON PREFLIGHT — <dungeon>`
  accent label, maximize + close. Zoom toolbar, legend and pills unchanged from the map
  above. Ctrl+wheel resize still applies.

### 7. HUD (`Hud.lua`)
- Rounded 9 px glass card, 1 px edge, drop shadow, 3 px accent rail down the left edge.
- Header keeps `NEXT i/n` / `STEP i/n` (12 px accent) and the ETA chip; the three 20 px
  icon buttons become rounded glass tiles (mark / map stay accent-lit while active).
- 2 px progress bar under the header showing step progress (i/n) instead of only the
  underline.
- Title stays EUI gold `#FFE878` 13 px; first objective white; rest dim. Travel line
  gains the mode glyph.
- Expanded map becomes a rounded inset (7 px) with vignette; goal ring with halo and the
  white player dot.
- Motion: the rail/edge flashes once when the step changes; no per-frame work (0.5 s
  ticker / `C_Timer`, same budget rules as today).

### 8. Motion
- Pulse on the live stop (list medallion, map badge, HUD goal): alpha 0.35 → 0.8, 1.6 s.
- Hover: 120 ms lift + accent edge + map hop highlight (existing behaviour, restyled).
- Pricing: progress fill eases to done/total; the 8-dot spinner becomes a 12-segment arc.
- Everything is driven by the existing ticker or `C_Timer.After`; no `OnUpdate` polling.

## Design tokens

| Token | Value | Notes |
|---|---|---|
| Accent | EUI `GetAccentColor()` (mock `#6FDCF0`) | sampled from the live client screenshot |
| Accent ink | `#06222A` | text on accent fills |
| Panel | `#181C25 → #0A0C12` vertical | 94–98 % alpha, plus a faint accent radial top-right |
| Card | `#242938 → #141720` | live card: accent wash at 11 % over the same base |
| Inset | `#06080C` 55 % | amber variant `#3C2C12` 32 % |
| Text | `#FFFFFF` / `#DCD9E6` / `#9C96AB` / `#6E6980` | hi / mid / lo / faint |
| Good / Warn / Danger / Portal | `#8CC47A` / `#E8AE5C` / `#E8796C` / `#B79CFF` | unchanged from today |
| Tracker title | `#FFE878` | EUI quest-tracker key, unchanged |
| Radius | 12 panel · 10 map · 8 card/inset · 7 button · 6 chip/tile · pill | |
| Type | 21 display · 13.5 card title · 12 body · 11 meta · 10.5 chip · 9.5 overline (+1.35 tracking) | |
| Elevation | panel `0 26px 60px rgba(0,0,0,.62)`; card `0 2px 9px rgba(0,0,0,.32)`; accent glow `0 0 18px accent@28%` | |

## Implementation map (when approved)

1. **Texture(s)** — one new asset in `DungeonPreflight/Media/df-round.tga`: 64 × 64
   32-bit TGA, power-of-two, white fill with alpha, 16 px corner radius, used as a
   9-slice (4 corners + 4 edges + centre, `SetTexCoord` crops). Baked by a new
   `dev/tools/make_textures.py` (checked in, deterministic) and committed. Optional
   second asset `df-glow.tga` (64 × 64 radial falloff) for halos if 9-slice glows look
   harsh; both are tinted with `SetVertexColor`. Not listed in the `.toc` (Media is loaded
   by path); `dev/tools/release.sh` already walks `DungeonPreflight/Media` and zips it, so
   new TGAs ship automatically — verify a rebuilt zip lists them.
2. **Helpers on `U`** (not module locals — `render()` is at the 60-upvalue ceiling):
   `U.round(parent, x, y, w, h, role)` creating/acquiring the 5–9 slices through the
   existing `U.acquire` pool keyed by parent+role+size-class, and
   `U.gradient(tex, dir, r1,g1,b1,a1, r2,g2,b2,a2)` wrapping `Texture:SetGradient`
   with a flat-fill fallback when absent (guard with `pcall`).
3. **`SunkenUI.lua`** — anchors by function (0.8.82-dev line numbers):
   - `Sunken.Open` 2215–2572: shell texture stack (top accent line, edge, gradient),
     header (logo tile, kicker, title, chips container), footer bar, zoom toolbar
     buttons, map card frame, scroll masks/thumbs.
   - `render` 955–2141: status → chips builder (replaces `statusParts` join at 1101–1105);
     hero block 1141–1184 (crest, motif, CTA); heading() 1242–1285 (glyph, count pill,
     fading rule); cardFrame/titleRow/chip/leg/obj 1417–1558 (medallion, meta line,
     duration pill, `NOW`) ; hearth tip 1570–1578; map overlay 1846–2139 (under-stroke in
     `U.drawCurve` call sites, `plotBadge` restyle, pulse registry, vignette, legend chips,
     toolbar state); minimized `setMinimized` 2160–2194 (drag strip).
   - `U.ModeStyle` 872–881: keep colours; add `under = 7` width per style or derive from
     `thick + 4`.
4. **`Hud.lua`** — `ensureFrame` 893–960 (bg, rail, header, progress track), header
   buttons 700–880 (glass tile), `render` area 1050–1165 (progress fill, map inset frame,
   goal halo, player glow, step-change flash).
5. **Pulse ticker** — extend the existing 0.5 s live ticker in `Sunken.Open` (2551) and
   `Hud.startTicker` to also set halo alpha; no new timer while the panel is closed.
6. **Persistence** — add `DungeonPreflightDB.ui.refresh` (boolean, default true) so the
   old look can be forced off with one line if EUI skinned something unexpected; the
   fallback path is today's square plates.

## Constraint checklist (Forever client, 0.8.82-dev)

- Lua 5.1 only: no `goto`/`//`/`_ENV`; new helpers on `U` to keep `render()` ≤ 60
  upvalues — verify with `luac5.1 -p -l DungeonPreflight/SunkenUI.lua | grep -o '[0-9]* upvalues' | sort -n | tail -1`.
- EUI skinning: custom button plates must be created **before** `skin.Button(b, { "qrPlate" })`
  and exposed on the button (`b.qrPlate`) — `WSkin.Restrip` fades unknown direct textures.
  Any re-skin loop (`applySkinToFrame`) must keep the same key list. The frame keeps its
  explicit `SetBackdrop` so EUI's Shell skin cannot add a second plate.
- Never vertex-colour Blizzard backdrop textures (the round badge lesson): discs stay
  `SetColorTexture` + `TempPortraitAlphaMask`; the new TGA is ours, so tinting it is safe.
- Atlas glyphs only behind `C_Texture.GetAtlasInfo` with the existing dot fallback; the
  new UI is otherwise pure `SetColorTexture` + our TGA.
- Secret values: no arithmetic/compare on any unit value added; health etc. untouched.
  No combat-log/CLEU, no secure snippets, no click-cast — buttons stay our own frames.
- Missing texture fallback: if `df-round.tga` fails to load (SetTexture returns false),
  `U.round` draws today's flat 1 px plates, so an old install cannot break the layout.
- `SetGradient` may not exist on this fork: every call is pcall-guarded and degrades to the
  flat `SetColorTexture` wash already used today.

## Test impact (offline gate is exact-count)

- `dev/tests/sunken_ui.lua` (301 checks) asserts exact texture/mask/atlas deltas
  (`maskCount - masksBefore == 13`, `roundBadges == 2`, `tinted == 1`, heading text via
  `allFontText()` and `hasExactFontText("NEXT")` / `" · N STOPS"`). Nightglass adds
  slices, pills, swatches and changes the heading composition, so those counts and the
  heading text assertions must be updated in the same commit as the code — never left
  red.
- `dev/tests/hud.lua` (98 asserts) checks flat tracker fill (`bgFound`), header line
  colour and exact header strings (`NEXT 1/3`, `STEP 2/3`, `ETA −`). Keep the strings;
  update colour and texture-shape assertions for the rail/progress/inset.
- `dev/tests/run.lua`, `ui.lua` and the toc-loading suites: keep new frame work lazy
  inside `ensureFrame()`/`Open()` (`CreateFrame` stub) — no file-scope frame building.
- `dev/wowlua/tests/panel.test.wowlua` and `hud.test.wowlua`: the `panel-plan` and `hud`
  screenshot goldens must be re-blessed **on the game PC** (`BLESS=1` refused on the
  gateway) and looked at. The text assertions (`hasText(panel(), "HEARTHSTONE")`,
  `"INSIDE SUNKEN TEMPLE"`, `"WARNINGS"`) must keep passing; the new legend/status chips
  should not remove those words.
- Add suites: `sunken_ui` block for `U.round` fallback (missing texture) and chip rules
  (zero counts dropped, singular `1 stop`), plus a `hud` assert for progress fill width
  at step i/n. Add them to `dev/tools/release.sh` and the CI workflow in the same change.

## Phases (each phase: code + tests + gate + one in-client probe)

1. **P1 — Shell, header, chips, footer, hero.** Biggest visual jump; touches only
   `Open()` and the top of `render()`. Re-bless `panel-plan` golden.
2. **P2 — Route column.** Rail, cards, medallion, meta line, duration pills, section
   headers, hearth tip card.
3. **P3 — Map column.** Vignette, title pill, zoom toolbar, legend chips, under-strokes,
   badge restyle, `YOU` pill, pulse.
4. **P4 — HUD + map-only.** Rail, glass tiles, progress bar, map inset, step flash.
5. **P5 — Motion + polish.** Pulse timing, hover easing, spinner arc, scroll fades.

## Decisions for the player

1. **Shell shape** — rounded glass (Nightglass) vs keeping square plates with only the
   new cards/chips/map polish. Rounded needs one 64 × 64 TGA in `Media/`; square needs
   none.
2. **Card density** — the mockup adds a meta line per stop (title / location on separate
   rows), so about one fewer card fits at default height (≈ 3.5 vs 4.5). Keep, or
   compress location back onto the title row?
3. **New map controls** — zoom toolbar + swatch legend: in scope for P3, or later?
4. **HUD progress bar** — 2 px step-progress under the HUD header: yes/no. (Adds 2 px to
   the collapsed HUD height.)
